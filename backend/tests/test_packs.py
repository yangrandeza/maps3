"""Pack estimates, limits, and the .maps3pack SQLite schema. Author: yangrandeza. MIT License."""

import os
import sqlite3

from app.geo import bbox_tile_count
from tests.conftest import running

WORLD = [-180, -85, 180, 85]
CITY = [-46.7, -23.7, -46.5, -23.4]


def _open_pack(app, pack_id: str) -> sqlite3.Connection:
    conn = sqlite3.connect(app.state.index.pack_path(pack_id))
    conn.row_factory = sqlite3.Row
    return conn


async def test_estimate_counts_and_rejects_huge_requests(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch, MAX_PACK_TILES=6000) as (client, _app):
        small = await client.post(
            "/api/v1/packs/estimate",
            json={"bbox": WORLD, "min_zoom": 0, "max_zoom": 6, "themes": ["light"]},
        )
        assert small.status_code == 200
        body = small.json()
        expected = bbox_tile_count(-180, -85, 180, 85, 0, 6)
        assert body["tile_count"] == expected
        assert body["tile_count"] <= 6000
        assert body["estimated_mb"] > 0
        assert body["themes"] == ["light"]

        both = await client.post(
            "/api/v1/packs/estimate",
            json={"bbox": WORLD, "min_zoom": 0, "max_zoom": 6, "themes": ["light", "dark"]},
        )
        assert both.status_code == 400
        assert "MAX_PACK_TILES" in both.json()["detail"]

        huge = await client.post(
            "/api/v1/packs/estimate",
            json={"bbox": WORLD, "min_zoom": 0, "max_zoom": 8, "themes": ["light"]},
        )
        assert huge.status_code == 400
        detail = huge.json()["detail"]
        assert "MAX_PACK_TILES" in detail
        assert int(detail.split()[2]) > 6000

        corridor = await client.post(
            "/api/v1/packs/estimate",
            json={
                "route_points": [[-23.55, -46.63], [-23.56, -46.64]],
                "corridor_km": 1,
                "min_zoom": 12,
                "max_zoom": 13,
                "themes": ["light"],
            },
        )
        assert corridor.status_code == 200
        assert corridor.json()["tile_count"] > 0


async def test_pack_sqlite_schema_fts_and_download(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        created = await client.post(
            "/api/v1/packs",
            json={
                "title": "Centro",
                "bbox": CITY,
                "min_zoom": 0,
                "max_zoom": 0,
                "themes": ["light"],
                "include_pois": True,
            },
        )
        assert created.status_code == 202
        pack_id = created.json()["id"]
        await app.state.tasks[pack_id]
        listing = await client.get("/api/v1/packs")
        pack = listing.json()["packs"][0]
        assert pack["id"] == pack_id
        assert pack["status"] == "ready"
        assert pack["progress"] == 1
        assert pack["size_bytes"] > 0
        assert pack["title"] == "Centro"
        assert pack["min_zoom"] == 0
        assert pack["max_zoom"] == 0
        assert pack["themes"] == ["light"]
        assert pack["created_at"]

        conn = _open_pack(app, pack_id)
        names = {row[0] for row in conn.execute("SELECT name FROM sqlite_master WHERE type IN ('table', 'virtual')")}
        # FTS4 also creates shadow tables; the virtual table itself is listed.
        assert {"metadata", "tiles", "pois", "pois_fts", "saved_routes"} <= names
        meta = dict(conn.execute("SELECT name, value FROM metadata"))
        assert meta["pack_id"] == pack_id
        assert meta["title"] == "Centro"
        assert meta["status"] == "ready"
        assert meta["themes"] == '["light"]'
        columns = [row[1] for row in conn.execute("PRAGMA table_info(tiles)")]
        assert columns == ["theme", "z", "x", "y", "data"]
        poi_columns = [row[1] for row in conn.execute("PRAGMA table_info(pois)")]
        assert poi_columns == ["id", "osm_id", "name", "category", "address", "lat", "lon"]
        route_columns = [row[1] for row in conn.execute("PRAGMA table_info(saved_routes)")]
        assert route_columns == ["id", "name", "json", "created_at"]
        tile = conn.execute("SELECT theme, z, x, y, data FROM tiles").fetchone()
        assert (tile["theme"], tile["z"], tile["x"], tile["y"]) == ("light", 0, 0, 0)
        assert bytes(tile["data"]).startswith(b"\x89PNG")
        pois = conn.execute("SELECT osm_id, name, category FROM pois ORDER BY name").fetchall()
        assert [row["name"] for row in pois] == ["Central Cafe", "Posto Central"]
        found = conn.execute(
            """
            SELECT p.osm_id, p.name
            FROM pois_fts
            JOIN pois p ON p.id = pois_fts.docid
            WHERE pois_fts MATCH ?
            """,
            ("Cafe",),
        ).fetchall()
        assert [row["name"] for row in found] == ["Central Cafe"]
        fuel = conn.execute(
            """
            SELECT p.name
            FROM pois_fts
            JOIN pois p ON p.id = pois_fts.docid
            WHERE pois_fts MATCH ?
            """,
            ("fuel",),
        ).fetchall()
        assert [row["name"] for row in fuel] == ["Posto Central"]
        conn.execute(
            "INSERT INTO saved_routes(id, name, json, created_at) VALUES (?, ?, ?, ?)",
            ("home", "Home", '{"distance_m": 10}', 1),
        )
        conn.commit()
        saved = conn.execute("SELECT name, json FROM saved_routes WHERE id='home'").fetchone()
        assert saved["name"] == "Home"
        conn.close()

        downloaded = await client.get(f"/api/v1/packs/{pack_id}/download")
        assert downloaded.status_code == 200
        assert downloaded.headers["accept-ranges"] == "bytes"
        assert int(downloaded.headers["content-length"]) == os.path.getsize(app.state.index.pack_path(pack_id))
        assert downloaded.content.startswith(b"SQLite format 3")
        partial = await client.get(
            f"/api/v1/packs/{pack_id}/download",
            headers={"Range": "bytes=0-12"},
        )
        assert partial.status_code == 206
        assert partial.content == b"SQLite format"
        assert partial.headers["content-range"].startswith("bytes 0-12/")
        assert partial.headers["accept-ranges"] == "bytes"

        removed = await client.delete(f"/api/v1/packs/{pack_id}")
        assert removed.status_code == 200
        assert (await client.get(f"/api/v1/packs/{pack_id}/download")).status_code == 404
        assert (await client.get("/api/v1/packs")).json()["packs"] == []


async def test_ready_pack_survives_restart_and_interrupted_build_is_marked(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        created = await client.post(
            "/api/v1/packs",
            json={"title": "Keep", "bbox": CITY, "min_zoom": 0, "max_zoom": 0, "themes": ["dark"]},
        )
        pack_id = created.json()["id"]
        await app.state.tasks[pack_id]

    async with running(tmp_path, monkeypatch) as (client, _app):
        packs = (await client.get("/api/v1/packs")).json()["packs"]
        assert packs[0]["id"] == pack_id
        assert packs[0]["status"] == "ready"

    index_path = os.path.join(tmp_path, "packs", "index.sqlite")
    pack_path = os.path.join(tmp_path, "packs", f"{pack_id}.maps3pack")
    os.remove(pack_path)
    conn = sqlite3.connect(index_path)
    conn.execute("UPDATE packs SET status='building' WHERE id=?", (pack_id,))
    conn.commit()
    conn.close()

    async with running(tmp_path, monkeypatch) as (client, _app):
        pack = (await client.get("/api/v1/packs")).json()["packs"][0]
        assert pack["status"] == "failed"
        assert pack["error"] == "interrupted"
