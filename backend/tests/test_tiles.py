"""Tile fetch, dark rendering, and disk cache. Author: yangrandeza. MIT License."""

import io

import httpx
from PIL import Image

from app.config import DEFAULT_TILE_USER_AGENT, OSM_TILE_URL, Settings
from app.tiles import automotive_dark, cache_theme
from tests.conftest import PNG, respond, running


async def test_tile_is_cached(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        first = await client.get("/api/v1/tiles/light/5/1/2.png")
        second = await client.get("/api/v1/tiles/osm/5/1/2.png")
        assert first.status_code == 200
        assert first.headers["content-type"].startswith("image/png")
        assert first.content == PNG
        assert second.content == PNG
        fetches = [item for item in app.state.upstream_log if str(item.url).endswith(".png")]
        assert len(fetches) == 1
        assert "tile.openstreetmap.org" in str(fetches[0].url)
        assert fetches[0].headers["user-agent"] == DEFAULT_TILE_USER_AGENT
        cached = app.state.cache.get_tile(cache_theme("light"), 5, 1, 2)
        assert cached == PNG


async def test_dark_reuses_open_tile_and_renders_locally(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        response = await client.get("/api/v1/tiles/dark/3/1/1.png")
        assert response.status_code == 200
        assert response.content.startswith(b"\x89PNG")
        fetches = [item for item in app.state.upstream_log if item.url.path.endswith(".png")]
        assert len(fetches) == 1
        assert "openstreetmap.org" in str(fetches[0].url)
        assert "carto" not in str(fetches[0].url)
        again = await client.get("/api/v1/tiles/dark/3/1/1.png")
        assert again.content == response.content
        assert len([item for item in app.state.upstream_log if item.url.path.endswith(".png")]) == 1
        assert app.state.cache.get_tile("light", 3, 1, 1) is None
        assert app.state.cache.get_tile(cache_theme("dark"), 3, 1, 1) == response.content


async def test_unknown_theme_and_bad_tile(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, _app):
        assert (await client.get("/api/v1/tiles/blue/1/0/0.png")).status_code == 404
        assert (await client.get("/api/v1/tiles/light/99/0/0.png")).status_code == 400
        assert (await client.get("/api/v1/tiles/light/2/9/0.png")).status_code == 404


async def test_cache_evicts_least_recently_used(tmp_path, monkeypatch):
    budget = (len(PNG) + 8) / (1024 * 1024)
    async with running(tmp_path, monkeypatch, TILE_CACHE_MAX_MB=budget) as (client, app):
        assert (await client.get("/api/v1/tiles/light/6/0/0.png")).status_code == 200
        assert (await client.get("/api/v1/tiles/light/6/1/0.png")).status_code == 200
        assert app.state.cache.get_tile(cache_theme("light"), 6, 0, 0) is None
        assert app.state.cache.get_tile(cache_theme("light"), 6, 1, 0) == PNG
        again = await client.get("/api/v1/tiles/light/6/0/0.png")
        assert again.status_code == 200
        paths = [item.url.path for item in app.state.upstream_log if item.url.path.endswith(".png")]
        assert paths.count("/6/0/0.png") == 2


async def test_topo_uses_opentopomap(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        response = await client.get("/api/v1/tiles/topo/4/2/3.png")
        assert response.status_code == 200
        assert "opentopomap.org" in str(app.state.upstream_log[0].url)


async def test_stale_unversioned_tiles_are_not_served(tmp_path, monkeypatch):
    async with running(tmp_path, monkeypatch) as (client, app):
        app.state.cache.put_tile("light", 4, 1, 1, PNG + b"stale")
        response = await client.get("/api/v1/tiles/light/4/1/1.png")
        assert response.content == PNG
        assert any(item.url.path == "/4/1/1.png" for item in app.state.upstream_log)


def test_carto_url_is_not_a_default(monkeypatch):
    monkeypatch.delenv("LIGHT_TILE_URL", raising=False)
    monkeypatch.delenv("TILE_USER_AGENT", raising=False)
    settings = Settings.from_env()
    assert settings.light_tile_url == OSM_TILE_URL
    assert "carto" not in settings.light_tile_url
    assert "carto" not in settings.topo_tile_url
    assert "proxy" not in settings.tile_user_agent.lower()
    monkeypatch.setenv("LIGHT_TILE_URL", "https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png")
    assert Settings.from_env().light_tile_url == OSM_TILE_URL


def _luminance(pixel) -> float:
    red, green, blue = pixel
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue


def test_white_osm_street_stays_lighter_than_land():
    image = Image.new("RGB", (2, 1))
    image.putpixel((0, 0), (255, 255, 255))
    image.putpixel((1, 0), (242, 239, 233))
    raw = io.BytesIO()
    image.save(raw, format="PNG")
    rendered = Image.open(io.BytesIO(automotive_dark(raw.getvalue()))).convert("RGB")
    road = rendered.getpixel((0, 0))
    land = rendered.getpixel((1, 0))
    assert road == (0x47, 0x56, 0x6B)
    assert _luminance(road) > _luminance(land) + 30


def test_dark_labels_are_brighter_than_the_previous_slate():
    image = Image.new("RGB", (1, 1), (48, 48, 48))
    raw = io.BytesIO()
    image.save(raw, format="PNG")
    rendered = Image.open(io.BytesIO(automotive_dark(raw.getvalue()))).convert("RGB")
    label = rendered.getpixel((0, 0))
    assert label == (0xF7, 0xFB, 0xFF)
    assert _luminance(label) > _luminance((0xE6, 0xED, 0xF5))
    assert cache_theme("dark") == "v4:dark"


def test_dark_transform_keeps_water_blue_and_land_dark():
    image = Image.new("RGB", (2, 1))
    image.putpixel((0, 0), (242, 239, 233))
    image.putpixel((1, 0), (170, 211, 223))
    raw = io.BytesIO()
    image.save(raw, format="PNG")
    rendered = Image.open(io.BytesIO(automotive_dark(raw.getvalue()))).convert("RGB")
    land = rendered.getpixel((0, 0))
    water = rendered.getpixel((1, 0))
    assert sum(land) < 180
    assert water[2] > water[0] and water[2] > water[1]


async def test_upstream_failure_is_bad_gateway(tmp_path, monkeypatch):
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith(".png"):
            return httpx.Response(503, text="nope")
        return respond(request)

    async with running(tmp_path, monkeypatch, handler=handler) as (client, _app):
        response = await client.get("/api/v1/tiles/light/4/1/1.png")
        assert response.status_code == 502
