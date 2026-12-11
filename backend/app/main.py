"""Maps3 HTTP API. Author: yangrandeza. MIT License."""

from __future__ import annotations

import asyncio
import hmac
import json
import os
from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI, HTTPException, Query, Request
from fastapi.responses import FileResponse, JSONResponse, Response

from app.cache import DiskCache
from app.config import Settings
from app.models import PackIn, RouteIn
from app.packs import PackIndex, new_pack_id, parse_pack_request, public_pack, reject_if_huge, run_build
from app.places import UpstreamError, search_places, search_pois
from app.routing import build_route
from app.tiles import fetch_tile_bytes, validate_tile

OPEN_PATHS = {"/health", "/openapi.json", "/docs", "/redoc"}


def passwords_match(supplied: str, expected: str) -> bool:
    if not supplied or not expected:
        return False
    left = supplied.encode("utf-8")
    right = expected.encode("utf-8")
    if len(left) != len(right):
        return False
    return hmac.compare_digest(left, right)


def authorized(request: Request) -> bool:
    settings: Settings = request.app.state.settings
    if not settings.password:
        return True
    path = request.url.path
    if path in OPEN_PATHS or path.startswith("/docs/"):
        return True
    header = request.headers.get("x-maps3-password", "")
    auth = request.headers.get("authorization", "")
    bearer = auth[7:].strip() if auth.lower().startswith("bearer ") else ""
    return passwords_match(header, settings.password) or passwords_match(bearer, settings.password)


async def init_app(app: FastAPI) -> None:
    if getattr(app.state, "ready", False):
        return
    settings: Settings = app.state.settings
    os.makedirs(settings.cache_dir, exist_ok=True)
    os.makedirs(settings.packs_dir, exist_ok=True)
    app.state.cache = DiskCache(
        os.path.join(settings.cache_dir, "cache.sqlite"),
        settings.tile_cache_max_bytes,
    )
    app.state.index = PackIndex(os.path.join(settings.packs_dir, "index.sqlite"), settings.packs_dir)
    app.state.index.reconcile()
    app.state.build_lock = asyncio.Lock()
    app.state.tasks = {}
    client_kwargs = {
        "timeout": httpx.Timeout(25.0, connect=10.0),
        "headers": {"User-Agent": settings.tile_user_agent},
        "follow_redirects": True,
        "limits": httpx.Limits(max_connections=4, max_keepalive_connections=2),
    }
    transport = getattr(app.state, "transport", None)
    if transport is not None:
        client_kwargs["transport"] = transport
    app.state.client = httpx.AsyncClient(**client_kwargs)
    app.state.ready = True


async def shutdown_app(app: FastAPI) -> None:
    if not getattr(app.state, "ready", False):
        return
    for task in list(getattr(app.state, "tasks", {}).values()):
        task.cancel()
    app.state.ready = False
    await app.state.client.aclose()
    app.state.cache.close()
    app.state.index.close()


@asynccontextmanager
async def lifespan(app: FastAPI):
    await init_app(app)
    try:
        yield
    finally:
        await shutdown_app(app)


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings.from_env()
    app = FastAPI(title="Maps3", version=settings.version, lifespan=lifespan)
    app.state.settings = settings
    app.state.ready = False
    app.state.transport = None
    app.state.tasks = {}
    register_routes(app)
    return app


def register_routes(app: FastAPI) -> None:
    @app.middleware("http")
    async def auth_middleware(request: Request, call_next):
        if not authorized(request):
            return JSONResponse({"detail": "unauthorized"}, status_code=401)
        return await call_next(request)

    @app.get("/health")
    async def health(request: Request):
        await init_app(request.app)
        return {"status": "ok", "version": request.app.state.settings.version}

    @app.get("/api/v1/tiles/{theme}/{z}/{x}/{y}.png")
    async def tile(theme: str, z: int, x: int, y: int, request: Request):
        await init_app(request.app)
        validate_tile(theme, z, x, y)
        try:
            data = await fetch_tile_bytes(request.app, theme, z, x, y)
        except UpstreamError as exc:
            raise HTTPException(status_code=502, detail="tile upstream failed") from exc
        return Response(
            content=data,
            media_type="image/png",
            headers={"Cache-Control": "public, max-age=86400"},
        )

    @app.get("/api/v1/search")
    async def search(
        request: Request,
        q: str = Query(..., min_length=1, max_length=200),
        lat: float | None = None,
        lon: float | None = None,
        limit: int = Query(8, ge=1, le=25),
        lang: str | None = None,
    ):
        await init_app(request.app)
        if lat is None and lon is not None or lon is None and lat is not None:
            raise HTTPException(status_code=400, detail="lat and lon must be sent together")
        if lat is not None and not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
            raise HTTPException(status_code=400, detail="invalid coordinate")
        try:
            results = await search_places(request.app, q, lat, lon, limit, lang)
        except UpstreamError as exc:
            raise HTTPException(status_code=502, detail="search upstream failed") from exc
        return {"results": results}

    @app.get("/api/v1/pois")
    async def pois(
        request: Request,
        lat: float,
        lon: float,
        radius: int = Query(1500, ge=50, le=20000),
        category: str = Query(...),
        limit: int = Query(30, ge=1, le=50),
    ):
        await init_app(request.app)
        if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
            raise HTTPException(status_code=400, detail="invalid coordinate")
        try:
            results = await search_pois(request.app, lat, lon, radius, category, limit)
        except UpstreamError as exc:
            raise HTTPException(status_code=502, detail="poi upstream failed") from exc
        return {"results": results}

    @app.post("/api/v1/route")
    async def route(body: RouteIn, request: Request):
        await init_app(request.app)
        try:
            return await build_route(request.app, body)
        except UpstreamError as exc:
            raise HTTPException(status_code=502, detail="routing upstream failed") from exc

    @app.get("/api/v1/packs")
    async def list_packs(request: Request):
        await init_app(request.app)
        return {"packs": request.app.state.index.list_public()}

    @app.post("/api/v1/packs/estimate")
    async def estimate(body: PackIn, request: Request):
        await init_app(request.app)
        settings = request.app.state.settings
        plan, _meta = parse_pack_request(body, settings, materialize=False)
        reject_if_huge(plan, settings)
        return {
            "tile_count": plan.count,
            "estimated_mb": round(plan.count * settings.tile_estimate_bytes / (1024 * 1024), 2),
            "max_pack_tiles": settings.max_pack_tiles,
            "bbox": plan.bbox,
            "min_zoom": plan.min_zoom,
            "max_zoom": plan.max_zoom,
            "themes": plan.themes,
            "adaptive": bool(plan.info),
            "route_plan": plan.info,
        }

    @app.post("/api/v1/packs", status_code=202)
    async def create_pack(body: PackIn, request: Request):
        await init_app(request.app)
        settings = request.app.state.settings
        plan, meta = parse_pack_request(body, settings, materialize=True)
        reject_if_huge(plan, settings)
        pack_id = new_pack_id()
        request.app.state.index.insert(
            pack_id,
            meta["title"],
            plan,
            meta["include_pois"],
            json.dumps({"title": meta["title"]}),
        )
        task = asyncio.create_task(run_build(request.app, pack_id, plan, meta["title"], meta["include_pois"], meta.get("route")))
        request.app.state.tasks[pack_id] = task
        row = request.app.state.index.get(pack_id)
        return public_pack(row)

    @app.get("/api/v1/packs/{pack_id}/download")
    async def download(pack_id: str, request: Request):
        await init_app(request.app)
        _check_id(pack_id)
        row = request.app.state.index.get(pack_id)
        if row is None or row["status"] == "failed":
            raise HTTPException(status_code=404, detail="pack not found")
        if row["status"] != "ready":
            raise HTTPException(status_code=409, detail="pack is not ready")
        path = request.app.state.index.pack_path(pack_id)
        if not os.path.isfile(path):
            raise HTTPException(status_code=404, detail="pack not found")
        return FileResponse(
            path,
            media_type="application/octet-stream",
            filename=f"{pack_id}.maps3pack",
        )

    @app.delete("/api/v1/packs/{pack_id}")
    async def delete_pack(pack_id: str, request: Request):
        await init_app(request.app)
        _check_id(pack_id)
        row = request.app.state.index.get(pack_id)
        if row is None:
            raise HTTPException(status_code=404, detail="pack not found")
        task = request.app.state.tasks.get(pack_id)
        if task is not None and not task.done():
            task.cancel()
        path = request.app.state.index.pack_path(pack_id)
        if os.path.isfile(path):
            os.remove(path)
        request.app.state.index.delete(pack_id)
        return {"deleted": pack_id}


def _check_id(pack_id: str) -> None:
    if len(pack_id) != 32 or any(char not in "0123456789abcdef" for char in pack_id):
        raise HTTPException(status_code=404, detail="pack not found")


app = create_app()
