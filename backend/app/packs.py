"""Offline .maps3pack builder. Author: yangrandeza. MIT License."""

from __future__ import annotations

import asyncio
import json
import os
import sqlite3
import uuid
from datetime import datetime, timezone

from fastapi import HTTPException

from app.geo import TilePlan, corridor_bbox, plan_tiles
from app.places import UpstreamError, pois_along_route, pois_in_bbox
from app.route_plan import plan_route_tiles
from app.routing import _simplify
from app.routing_graph import compile_highways, fetch_highways, mark_graph_absent, store_graph
from app.tiles import cache_theme, fetch_tile_bytes

MAX_ROUTE_POINTS = 8000
MAX_MANEUVER_POINTS = 3000
ENDPOINT_GRAPH_DEG = 0.08
ENDPOINT_POI_DEG = 0.05
TILE_ATTEMPTS = 3
FAIL_PAUSE_AFTER = 25
FAIL_ABORT_AFTER = 150

PACK_SCHEMA = """
CREATE TABLE IF NOT EXISTS metadata(
    name TEXT PRIMARY KEY,
    value TEXT
);
CREATE TABLE IF NOT EXISTS tiles(
    theme TEXT,
    z INTEGER,
    x INTEGER,
    y INTEGER,
    data BLOB,
    PRIMARY KEY (theme, z, x, y)
);
CREATE TABLE IF NOT EXISTS pois(
    id INTEGER PRIMARY KEY,
    osm_id TEXT,
    name TEXT,
    category TEXT,
    address TEXT,
    lat REAL,
    lon REAL
);
CREATE VIRTUAL TABLE IF NOT EXISTS pois_fts USING fts4(
    content='pois',
    name,
    category,
    address,
    tokenize=unicode61
);
CREATE TABLE IF NOT EXISTS saved_routes(
    id TEXT PRIMARY KEY,
    name TEXT,
    json TEXT,
    created_at INTEGER
);
CREATE INDEX IF NOT EXISTS idx_pois_category ON pois(category);
CREATE TABLE IF NOT EXISTS routing_graph(
    name TEXT PRIMARY KEY,
    data BLOB NOT NULL
);
"""

INDEX_SCHEMA = """
CREATE TABLE IF NOT EXISTS packs (
    id TEXT PRIMARY KEY,
    title TEXT,
    status TEXT,
    progress REAL,
    size_bytes INTEGER,
    bbox TEXT,
    min_zoom INTEGER,
    max_zoom INTEGER,
    themes TEXT,
    error TEXT,
    created_at TEXT,
    tile_count INTEGER,
    done_tiles INTEGER,
    include_pois INTEGER,
    request_json TEXT
);
"""


def _now() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def clean_themes(themes: list[str]) -> list[str]:
    cleaned = []
    for theme in themes:
        if theme not in ("light", "dark", "topo", "osm"):
            raise HTTPException(status_code=400, detail="theme must be light, dark, osm, or topo")
        if theme not in cleaned:
            cleaned.append(theme)
    if not cleaned:
        raise HTTPException(status_code=400, detail="at least one theme is required")
    return cleaned


def _pairs(raw, name: str) -> list[tuple[float, float]]:
    points: list[tuple[float, float]] = []
    for pair in raw:
        if not isinstance(pair, (list, tuple)) or len(pair) < 2:
            raise HTTPException(status_code=400, detail=f"{name} must be [lat, lon] pairs")
        lat, lon = float(pair[0]), float(pair[1])
        if not (-90.0 <= lat <= 90.0 and -180.0 <= lon <= 180.0):
            raise HTTPException(status_code=400, detail="invalid route coordinate")
        points.append((lat, lon))
    return points


def route_tile_budget(settings, theme_count: int) -> int:
    """Per-theme tile budget for adaptive route packs (never above MAX_PACK_TILES)."""
    per_theme = max(1, settings.max_pack_tiles // max(1, theme_count))
    return max(1, min(settings.route_pack_max_tiles, per_theme))


def parse_pack_request(body, settings, materialize: bool) -> tuple[TilePlan, dict]:
    title = (body.title or "Pack").strip() or "Pack"
    title = title[:80]
    if body.min_zoom < 0 or body.max_zoom > 19 or body.min_zoom > body.max_zoom:
        raise HTTPException(status_code=400, detail="invalid zoom range")
    themes = clean_themes(list(body.themes))
    corridor = min(30.0, max(0.2, float(body.corridor_km)))
    meta = {
        "title": title,
        "include_pois": bool(body.include_pois),
        "corridor_km": corridor,
        "route": None,
    }
    raw_route = body.route_points or getattr(body, "route_geometry", None)
    if raw_route:
        points = _pairs(raw_route, "route_points")
        if len(points) < 2:
            raise HTTPException(status_code=400, detail="route_points needs at least two points")
        if len(points) > MAX_ROUTE_POINTS:
            points = [tuple(pair) for pair in _simplify([list(pair) for pair in points], MAX_ROUTE_POINTS)]
        maneuvers = None
        raw_maneuvers = getattr(body, "maneuver_points", None)
        if raw_maneuvers:
            maneuvers = _pairs(raw_maneuvers, "maneuver_points")[:MAX_MANEUVER_POINTS]
        budget = route_tile_budget(settings, len(themes))
        route_plan = plan_route_tiles(
            points,
            maneuvers,
            corridor_km=corridor,
            max_zoom=body.max_zoom,
            budget=budget,
        )
        positions = route_plan.tiles
        box = corridor_bbox(points, max(corridor, 4.0))
        plan = TilePlan(
            count=len(positions) * len(themes),
            bbox=box,
            tiles=sorted(positions) if materialize else None,
            over_limit=False,
            min_zoom=route_plan.min_zoom,
            max_zoom=route_plan.max_zoom,
            themes=themes,
            info=route_plan.info,
        )
        meta["route"] = {"points": points, "maneuvers": maneuvers}
        return plan, meta

    if body.bbox is None:
        raise HTTPException(status_code=400, detail="bbox or route_points is required")
    if len(body.bbox) != 4:
        raise HTTPException(status_code=400, detail="bbox must be [west, south, east, north]")
    west, south, east, north = [float(value) for value in body.bbox]
    if west >= east or south >= north:
        raise HTTPException(status_code=400, detail="bbox is empty or crosses the antimeridian")
    if not (-180.0 <= west <= 180.0 and -180.0 <= east <= 180.0):
        raise HTTPException(status_code=400, detail="invalid longitude")
    if not (-85.1 <= south <= 85.1 and -85.1 <= north <= 85.1):
        raise HTTPException(status_code=400, detail="invalid latitude")
    plan = plan_tiles(
        bbox=[west, south, east, north],
        route_points=None,
        corridor_km=corridor,
        min_zoom=body.min_zoom,
        max_zoom=body.max_zoom,
        themes=themes,
        max_tiles=settings.max_pack_tiles,
        materialize=materialize,
    )
    return plan, meta


def reject_if_huge(plan: TilePlan, settings) -> None:
    """Area packs over MAX_PACK_TILES are refused. Route packs are adaptive and always fit."""
    if plan.info and plan.info.get("adaptive"):
        return
    if plan.over_limit:
        raise HTTPException(
            status_code=400,
            detail=f"tile count {plan.count} exceeds MAX_PACK_TILES {settings.max_pack_tiles}",
        )


class PackIndex:
    def __init__(self, path: str, packs_dir: str) -> None:
        os.makedirs(packs_dir, exist_ok=True)
        self.packs_dir = packs_dir
        self._closed = False
        self.conn = sqlite3.connect(path, check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.executescript(INDEX_SCHEMA)
        self.conn.commit()

    def close(self) -> None:
        if self._closed:
            return
        self._closed = True
        self.conn.close()

    def pack_path(self, pack_id: str) -> str:
        return os.path.join(self.packs_dir, f"{pack_id}.maps3pack")

    def reconcile(self) -> None:
        rows = self.conn.execute("SELECT id, status FROM packs").fetchall()
        for row in rows:
            if row["status"] not in ("building", "queued"):
                continue
            file_status = self._file_status(row["id"])
            path = self.pack_path(row["id"])
            if file_status == "ready" and os.path.isfile(path):
                self.conn.execute(
                    "UPDATE packs SET status='ready', progress=1, size_bytes=?, error=NULL WHERE id=?",
                    (os.path.getsize(path), row["id"]),
                )
            else:
                self.conn.execute(
                    "UPDATE packs SET status='failed', error='interrupted' WHERE id=?",
                    (row["id"],),
                )
        self.conn.commit()

    def _file_status(self, pack_id: str) -> str | None:
        path = self.pack_path(pack_id)
        if not os.path.isfile(path):
            return None
        try:
            conn = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
            found = conn.execute("SELECT value FROM metadata WHERE name='status'").fetchone()
            conn.close()
        except sqlite3.Error:
            return None
        return found[0] if found else None

    def insert(self, pack_id: str, title: str, plan: TilePlan, include_pois: bool, request_json: str) -> None:
        self.conn.execute(
            """
            INSERT INTO packs(
                id, title, status, progress, size_bytes, bbox, min_zoom, max_zoom, themes,
                error, created_at, tile_count, done_tiles, include_pois, request_json
            ) VALUES (?, ?, 'queued', 0, 0, ?, ?, ?, ?, NULL, ?, ?, 0, ?, ?)
            """,
            (
                pack_id,
                title,
                json.dumps(plan.bbox),
                plan.min_zoom,
                plan.max_zoom,
                json.dumps(plan.themes),
                _now(),
                plan.count,
                1 if include_pois else 0,
                request_json,
            ),
        )
        self.conn.commit()

    def update(self, pack_id: str, **fields) -> None:
        if not fields:
            return
        keys = list(fields)
        assignments = ", ".join(f"{key}=?" for key in keys)
        self.conn.execute(
            f"UPDATE packs SET {assignments} WHERE id=?",
            [fields[key] for key in keys] + [pack_id],
        )
        self.conn.commit()

    def get(self, pack_id: str):
        return self.conn.execute("SELECT * FROM packs WHERE id=?", (pack_id,)).fetchone()

    def delete(self, pack_id: str) -> None:
        self.conn.execute("DELETE FROM packs WHERE id=?", (pack_id,))
        self.conn.commit()

    def list_public(self) -> list[dict]:
        rows = self.conn.execute("SELECT * FROM packs ORDER BY created_at DESC").fetchall()
        return [public_pack(row) for row in rows]


def public_pack(row) -> dict:
    bbox = json.loads(row["bbox"]) if row["bbox"] else None
    themes = json.loads(row["themes"]) if row["themes"] else []
    return {
        "id": row["id"],
        "title": row["title"],
        "status": row["status"],
        "progress": row["progress"],
        "size_bytes": row["size_bytes"],
        "bbox": bbox,
        "min_zoom": row["min_zoom"],
        "max_zoom": row["max_zoom"],
        "themes": themes,
        "created_at": row["created_at"],
        "tile_count": row["tile_count"],
        "error": row["error"],
    }


def _write_metadata(conn: sqlite3.Connection, values: dict[str, str]) -> None:
    conn.executemany(
        "INSERT OR REPLACE INTO metadata(name, value) VALUES (?, ?)",
        list(values.items()),
    )


def create_pack_file(path: str, pack_id: str, title: str, plan: TilePlan) -> sqlite3.Connection:
    conn = sqlite3.connect(path)
    conn.executescript(PACK_SCHEMA)
    _write_metadata(
        conn,
        {
            "pack_id": pack_id,
            "title": title,
            "bbox": json.dumps(plan.bbox),
            "min_zoom": str(plan.min_zoom),
            "max_zoom": str(plan.max_zoom),
            "themes": json.dumps(plan.themes),
            "created_at": _now(),
            "status": "building",
            "tile_count": str(plan.count),
        },
    )
    conn.commit()
    return conn


def finish_fts(conn: sqlite3.Connection) -> None:
    conn.execute("INSERT INTO pois_fts(pois_fts) VALUES('rebuild')")
    conn.commit()


def _span_ok(bbox: list[float], limit_deg: float) -> bool:
    west, south, east, north = bbox
    return (east - west) <= limit_deg and (north - south) <= limit_deg


def _around(point: tuple[float, float], deg: float) -> list[float]:
    lat, lon = point
    return [lon - deg, lat - deg, lon + deg, lat + deg]


def graph_bbox_for(plan: TilePlan, route: dict | None, settings) -> list[float] | None:
    """Area for the offline road graph. A full-route Overpass query on a 500+ km trip
    times out, so long routes keep a graph around the destination (where re-routing
    in dense city streets matters most) and use the server route for the rest."""
    if _span_ok(plan.bbox, settings.graph_max_span_deg):
        return list(plan.bbox)
    if route and route.get("points"):
        return _around(route["points"][-1], ENDPOINT_GRAPH_DEG)
    return None


async def attach_routing_graph(app, conn, bbox: list[float] | None) -> None:
    if bbox is None:
        mark_graph_absent(conn)
        return
    west, south, east, north = bbox
    try:
        elements = await fetch_highways(app, south, west, north, east)
        graph = compile_highways(elements)
    except Exception:
        graph = None
    if graph is None:
        mark_graph_absent(conn)
        return
    store_graph(conn, graph, len(graph.nodes), len(graph.edges))
    _write_metadata(conn, {"graph_bbox": json.dumps([round(value, 6) for value in bbox])})


async def collect_pois(app, plan: TilePlan, route: dict | None) -> list[dict]:
    settings = app.state.settings
    found: dict[str, dict] = {}
    areas: list[list[float]] = []
    along: list[tuple[float, float]] = []
    if route is None or _span_ok(plan.bbox, settings.graph_max_span_deg):
        areas.append(list(plan.bbox))
    else:
        areas.append(_around(route["points"][0], ENDPOINT_POI_DEG))
        areas.append(_around(route["points"][-1], ENDPOINT_POI_DEG))
        along = [tuple(pair) for pair in _simplify([list(pair) for pair in route["points"]], 300)]
    for west, south, east, north in areas:
        try:
            places = await pois_in_bbox(app, south, west, north, east)
        except Exception:
            places = []
        for place in places:
            found.setdefault(str(place["id"]), place)
    if along:
        try:
            places = await pois_along_route(app, along)
        except Exception:
            places = []
        for place in places:
            found.setdefault(str(place["id"]), place)
    return list(found.values())


async def _fetch_with_retry(app, theme: str, z: int, x: int, y: int) -> bytes | None:
    delay_ms = app.state.settings.pack_retry_delay_ms
    for attempt in range(TILE_ATTEMPTS):
        try:
            return await fetch_tile_bytes(app, theme, z, x, y)
        except UpstreamError:
            if attempt + 1 < TILE_ATTEMPTS and delay_ms:
                await asyncio.sleep(delay_ms * (attempt + 1) * 2 / 1000.0)
        except Exception:
            return None
    return None


def _upstream_cached(app, theme: str, z: int, x: int, y: int) -> bool:
    source = "topo" if theme == "topo" else "light"
    try:
        return app.state.cache.has_tile(cache_theme(source), z, x, y)
    except Exception:
        return False


async def run_build(app, pack_id: str, plan: TilePlan, title: str, include_pois: bool, route: dict | None = None) -> None:
    index: PackIndex = app.state.index
    settings = app.state.settings
    path = index.pack_path(pack_id)
    conn = None
    try:
        async with app.state.build_lock:
            current = index.get(pack_id)
            if current is None:
                return
            index.update(pack_id, status="building", progress=0, error=None)
            conn = create_pack_file(path, pack_id, title, plan)
            if plan.info:
                _write_metadata(conn, {"route_plan": json.dumps(plan.info), "overzoom": "1"})
            tiles = plan.tiles or []
            total = max(1, len(tiles) * len(plan.themes))
            done = 0
            stored = 0
            missing = 0
            failures_in_a_row = 0
            for z, x, y in tiles:
                network = False
                for theme in plan.themes:
                    if not network and not _upstream_cached(app, theme, z, x, y):
                        network = True
                    data = await _fetch_with_retry(app, theme, z, x, y)
                    if data:
                        stored_theme = "light" if theme == "osm" else theme
                        conn.execute(
                            "INSERT OR REPLACE INTO tiles(theme, z, x, y, data) VALUES (?, ?, ?, ?, ?)",
                            (stored_theme, z, x, y, data),
                        )
                        stored += 1
                        failures_in_a_row = 0
                    else:
                        missing += 1
                        failures_in_a_row += 1
                        if failures_in_a_row >= FAIL_ABORT_AFTER:
                            raise RuntimeError("tile server unavailable")
                        if failures_in_a_row % FAIL_PAUSE_AFTER == 0 and settings.pack_retry_delay_ms:
                            await asyncio.sleep(15)
                    done += 1
                    if done % 10 == 0 or done == total:
                        conn.commit()
                        index.update(pack_id, done_tiles=done, progress=round(done / total * 0.9, 4))
                delay = settings.pack_tile_delay_ms
                if delay and network:
                    await asyncio.sleep(delay / 1000.0)
            if stored == 0:
                raise RuntimeError("no tiles downloaded")
            conn.commit()
            if include_pois:
                index.update(pack_id, progress=0.92)
                for place in await collect_pois(app, plan, route):
                    conn.execute(
                        """
                        INSERT INTO pois(osm_id, name, category, address, lat, lon)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """,
                        (
                            place["id"],
                            place["name"],
                            place["category"],
                            place["address"],
                            place["lat"],
                            place["lon"],
                        ),
                    )
            finish_fts(conn)
            index.update(pack_id, progress=0.95)
            await attach_routing_graph(app, conn, graph_bbox_for(plan, route, settings))
            if route and route.get("points"):
                saved = {
                    "geometry": [[round(lat, 6), round(lon, 6)] for lat, lon in route["points"]],
                    "maneuver_points": [[round(lat, 6), round(lon, 6)] for lat, lon in (route.get("maneuvers") or [])],
                }
                conn.execute(
                    "INSERT OR REPLACE INTO saved_routes(id, name, json, created_at) VALUES (?, ?, ?, ?)",
                    ("pack-route", title, json.dumps(saved), int(datetime.now(timezone.utc).timestamp())),
                )
            _write_metadata(conn, {"status": "ready", "tile_count": str(stored), "missing_tiles": str(missing)})
            conn.commit()
            conn.close()
            conn = None
            index.update(
                pack_id,
                status="ready",
                progress=1,
                size_bytes=os.path.getsize(path),
                done_tiles=done,
                error=None,
            )
    except asyncio.CancelledError:
        if conn is not None:
            conn.close()
        if os.path.isfile(path):
            os.remove(path)
        if index.get(pack_id) is not None:
            index.update(pack_id, status="failed", error="cancelled")
        raise
    except Exception as exc:
        if conn is not None:
            conn.close()
        if os.path.isfile(path):
            try:
                os.remove(path)
            except OSError:
                pass
        if index.get(pack_id) is not None:
            index.update(pack_id, status="failed", error=str(exc)[:300])


def new_pack_id() -> str:
    return uuid.uuid4().hex
