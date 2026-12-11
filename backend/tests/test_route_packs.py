"""Adaptive route packs (v1.2.3): long trips are never rejected. Author: yangrandeza. MIT License."""

import json
import math
import os
import sqlite3

import httpx

from app.config import Settings
from app.geo import densify, infer_turn_points, tile_xy
from app.models import PackIn
from app.packs import parse_pack_request, route_tile_budget
from app.route_plan import plan_route_tiles
from tests.conftest import respond, running

ROUTES = json.load(open(os.path.join(os.path.dirname(__file__), "fixtures", "brazil_routes.json")))
NAMES = ("goiania_urban", "jatai_brasilia", "oiapoque_chui")


def _body(name: str, maneuvers: bool = True, **extra) -> dict:
    route = ROUTES[name]
    body = {
        "title": name,
        "route_points": route["geometry"],
        "corridor_km": 1.5,
        "min_zoom": 12,
        "max_zoom": 15,
        "themes": ["light", "dark"],
        "include_pois": True,
    }
    if maneuvers:
        body["maneuver_points"] = [step["location"] for step in route["steps"]]
    body.update(extra)
    return body


def _tiles(name: str, maneuvers: bool = True, **extra):
    plan, meta = parse_pack_request(PackIn(**_body(name, maneuvers, **extra)), Settings(), materialize=True)
    return plan, set(plan.tiles)


def test_fixture_endpoints_match_the_real_trips():
    jb = ROUTES["jatai_brasilia"]["geometry"]
    assert abs(jb[0][0] + 17.88) < 0.05 and abs(jb[-1][0] + 15.79) < 0.05
    oc = ROUTES["oiapoque_chui"]["geometry"]
    assert oc[0][0] > 3.0 and oc[-1][0] < -33.0
    assert ROUTES["jatai_brasilia"]["distance_km"] > 500
    assert ROUTES["oiapoque_chui"]["distance_km"] > 5000


async def test_estimate_never_rejects_routes_of_any_length(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        for name in NAMES:
            for with_maneuvers in (True, False):
                response = await client.post("/api/v1/packs/estimate", json=_body(name, with_maneuvers))
                assert response.status_code == 200, (name, response.text)
                body = response.json()
                assert body["adaptive"] is True
                assert 0 < body["tile_count"] <= body["max_pack_tiles"] == 12000
                assert body["tile_count"] <= 2 * 5000
                assert body["estimated_mb"] < 200
                assert body["min_zoom"] == 6 and body["max_zoom"] == 15
                plan = body["route_plan"]
                assert plan["maneuver_source"] == ("client" if with_maneuvers else "inferred")


async def test_old_client_body_with_80_points_is_accepted(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        for name in ("jatai_brasilia", "oiapoque_chui"):
            geometry = ROUTES[name]["geometry"]
            step = len(geometry) // 80 + 1
            points = geometry[::step] + [geometry[-1]]
            body = {"route_points": points, "corridor_km": 1.5, "min_zoom": 12, "max_zoom": 15, "themes": ["light", "dark"]}
            response = await client.post("/api/v1/packs/estimate", json=body)
            assert response.status_code == 200
            assert response.json()["tile_count"] <= 12000


async def test_route_geometry_alias(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        body = _body("jatai_brasilia")
        body["route_geometry"] = body.pop("route_points")
        response = await client.post("/api/v1/packs/estimate", json=body)
        assert response.status_code == 200
        assert response.json()["adaptive"] is True


def _assert_detail_and_continuity(name: str, plan, tiles, maneuvers=None):
    info = plan.info
    if maneuvers is None:
        maneuvers = [step["location"] for step in ROUTES[name]["steps"]]
    route = ROUTES[name]["geometry"]
    for lat, lon in (route[0], route[-1]):
        for zoom in (14, 15):
            assert (zoom, *tile_xy(lat, lon, zoom)) in tiles, (name, "endpoint", zoom)
    if not info["trimmed"]:
        for lat, lon in maneuvers:
            assert (15, *tile_xy(lat, lon, 15)) in tiles, (name, "maneuver", lat, lon)
            assert (14, *tile_xy(lat, lon, 14)) in tiles
    low, high = info["corridor_zooms"]
    points = [tuple(point) for point in route]
    for lat, lon in densify(points, 150.0):
        for zoom in range(6, high + 1):
            assert (zoom, *tile_xy(lat, lon, zoom)) in tiles, (name, "gap", zoom, lat, lon)


def test_short_urban_route_gets_street_level_corridor():
    plan, tiles = _tiles("goiania_urban")
    assert plan.info["corridor_zooms"] == [11, 15]
    assert plan.count <= 1000
    _assert_detail_and_continuity("goiania_urban", plan, tiles)


def test_jatai_brasilia_keeps_every_maneuver_sharp():
    plan, tiles = _tiles("jatai_brasilia")
    info = plan.info
    assert info["corridor_zooms"][1] >= 13
    assert info["maneuver_radius_m"] >= 800
    assert not info["trimmed"]
    assert len(tiles) <= 5000
    _assert_detail_and_continuity("jatai_brasilia", plan, tiles)
    # Brasília (destination) street grid at z15 around the Eixo Monumental.
    lat, lon = ROUTES["jatai_brasilia"]["geometry"][-1]
    x, y = tile_xy(lat, lon, 15)
    ring = [(15, x + dx, y + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1)]
    assert all(tile in tiles for tile in ring)


def test_oiapoque_chui_fits_and_stays_continuous():
    plan, tiles = _tiles("oiapoque_chui")
    assert len(tiles) <= 5000
    assert plan.count <= 12000
    _assert_detail_and_continuity("oiapoque_chui", plan, tiles)


def test_inferred_maneuvers_cover_turns_without_client_points():
    plan, tiles = _tiles("jatai_brasilia", maneuvers=False)
    assert plan.info["maneuver_source"] == "inferred"
    assert plan.info["maneuvers_total"] >= 5
    route = [tuple(point) for point in ROUTES["jatai_brasilia"]["geometry"]]
    inferred = infer_turn_points(route)
    _assert_detail_and_continuity("jatai_brasilia", plan, tiles, inferred)


def test_huge_maneuver_count_is_trimmed_but_fits():
    route = [tuple(point) for point in ROUTES["oiapoque_chui"]["geometry"]]
    maneuvers = densify(route, 1500.0)[1:-1]
    assert len(maneuvers) > 3000
    plan = plan_route_tiles(route, maneuvers[:3000], corridor_km=1.5, max_zoom=15, budget=4000)
    assert len(plan.tiles) <= 4000
    for lat, lon in (route[0], route[-1]):
        assert (15, *tile_xy(lat, lon, 15)) in plan.tiles
    assert plan.info["maneuvers_detailed"] > 0


def test_budget_respects_max_pack_tiles():
    settings = Settings(max_pack_tiles=3000, route_pack_max_tiles=5000)
    assert route_tile_budget(settings, 2) == 1500
    plan, _meta = parse_pack_request(PackIn(**_body("oiapoque_chui")), settings, materialize=False)
    assert plan.count <= 3000


async def test_long_route_build_skips_full_bbox_graph_and_keeps_route(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        created = await client.post("/api/v1/packs", json=_body("jatai_brasilia"))
        assert created.status_code == 202
        pack_id = created.json()["id"]
        await app.state.tasks[pack_id]
        row = app.state.index.get(pack_id)
        assert row["status"] == "ready", row["error"]
        conn = sqlite3.connect(app.state.index.pack_path(pack_id))
        meta = dict(conn.execute("SELECT name, value FROM metadata"))
        assert meta["overzoom"] == "1"
        assert json.loads(meta["route_plan"])["adaptive"] is True
        assert meta["missing_tiles"] == "0"
        saved = json.loads(conn.execute("SELECT json FROM saved_routes WHERE id='pack-route'").fetchone()[0])
        assert len(saved["geometry"]) == len(ROUTES["jatai_brasilia"]["geometry"])
        assert len(saved["maneuver_points"]) == len(ROUTES["jatai_brasilia"]["steps"])
        dest = ROUTES["jatai_brasilia"]["geometry"][-1]
        z, x, y = 15, *tile_xy(dest[0], dest[1], 15)
        assert conn.execute("SELECT COUNT(*) FROM tiles WHERE z=? AND x=? AND y=?", (z, x, y)).fetchone()[0] == 2
        conn.close()
        bodies = [request.content.decode() for request in app.state.upstream_log if request.method == "POST"]
        highway = [body for body in bodies if '"highway"' in body]
        assert highway, "destination graph query expected"
        for body in highway:
            south, west, north, east = [float(v) for v in body.split('$"](')[1].split(")")[0].split(",")]
            assert north - south < 0.5 and east - west < 0.5
        assert any("around:" in body for body in bodies)


async def test_transient_tile_errors_are_retried(tmp_path, monkeypatch):
    seen: dict[str, int] = {}

    def flaky(request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith(".png"):
            key = request.url.path
            seen[key] = seen.get(key, 0) + 1
            if seen[key] == 1:
                return httpx.Response(503, text="busy")
        return respond(request)

    async with running(tmp_path, monkeypatch, handler=flaky) as (client, app):
        created = await client.post("/api/v1/packs", json=_body("goiania_urban", themes=["light"]))
        pack_id = created.json()["id"]
        await app.state.tasks[pack_id]
        row = app.state.index.get(pack_id)
        assert row["status"] == "ready"
        conn = sqlite3.connect(app.state.index.pack_path(pack_id))
        stored = conn.execute("SELECT COUNT(*) FROM tiles").fetchone()[0]
        conn.close()
        assert stored == row["tile_count"]
        assert row["progress"] == 1


async def test_area_packs_still_refuse_huge_boxes(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        response = await client.post(
            "/api/v1/packs/estimate",
            json={"bbox": [-180, -85, 180, 85], "min_zoom": 0, "max_zoom": 9, "themes": ["light"]},
        )
        assert response.status_code == 400
        assert "MAX_PACK_TILES" in response.json()["detail"]
