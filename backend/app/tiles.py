"""Open tile fetch, dark-style rendering, and disk cache. Author: yangrandeza. MIT License."""

from __future__ import annotations

import asyncio
import io

import httpx
from fastapi import HTTPException
from PIL import Image, ImageEnhance, ImageOps

from app.places import UpstreamError

PNG = b"\x89PNG"
CACHE_REVISION = "v4"
PUBLIC_THEMES = ("light", "osm", "dark", "topo")


def cache_theme(theme: str) -> str:
    public = "light" if theme in ("light", "osm") else theme
    return f"{CACHE_REVISION}:{public}"


def tile_url(settings, theme: str, z: int, x: int, y: int) -> str:
    template = settings.topo_tile_url if theme == "topo" else settings.light_tile_url
    subdomain = "abc"[(x + y) % 3]
    return (
        template.replace("{z}", str(z))
        .replace("{x}", str(x))
        .replace("{y}", str(y))
        .replace("{s}", subdomain)
    )


def validate_tile(theme: str, z: int, x: int, y: int) -> None:
    if theme not in PUBLIC_THEMES:
        raise HTTPException(status_code=404, detail="unknown theme")
    if z < 0 or z > 19:
        raise HTTPException(status_code=400, detail="zoom out of range")
    limit = 1 << z
    if x < 0 or y < 0 or x >= limit or y >= limit:
        raise HTTPException(status_code=404, detail="tile out of range")


def _hue_rotate_inverted(image: Image.Image) -> Image.Image:
    inverted = ImageOps.invert(image)
    hue, saturation, value = inverted.convert("HSV").split()
    hue = hue.point(lambda channel: (channel + 128) % 256)
    rotated = Image.merge("HSV", (hue, saturation, value)).convert("RGB")
    rotated = ImageEnhance.Brightness(rotated).enhance(0.95)
    return ImageEnhance.Contrast(rotated).enhance(1.05)


def automotive_dark(png: bytes) -> bytes:
    """Night map from a standard OSM tile.

    Near-white residential streets stay a medium slate, lighter than the dark
    land. Water, parks, highways, and labels keep their roles.
    """
    source = Image.open(io.BytesIO(png)).convert("RGB")
    rendered = _hue_rotate_inverted(source)
    src = source.load()
    out = rendered.load()
    width, height = source.size
    road = (0x47, 0x56, 0x6B)
    land = (0x16, 0x1C, 0x26)
    water = (0x0E, 0x24, 0x3D)
    park = (0x16, 0x2C, 0x22)
    label = (0xF7, 0xFB, 0xFF)
    amber = (0xE0, 0xA0, 0x30)
    for y in range(height):
        for x in range(width):
            red, green, blue = src[x, y]
            low = min(red, green, blue)
            high = max(red, green, blue)
            if low >= 242 and high - low <= 14:
                out[x, y] = road
            elif high <= 110 and high - low <= 28:
                out[x, y] = label
            elif blue > red + 12 and blue >= green and red >= 120 and green >= 150:
                out[x, y] = water
            elif green > red + 8 and green >= blue and green >= 170 and red >= 140:
                out[x, y] = park
            elif red >= 200 and green >= 120 and blue <= 140 and red + 15 >= green:
                out[x, y] = amber
            else:
                treated = out[x, y]
                if sum(treated) > 210 and low >= 210:
                    out[x, y] = land
    output = io.BytesIO()
    rendered.save(output, format="PNG")
    return output.getvalue()


async def _download_tile(app, theme: str, z: int, x: int, y: int) -> bytes:
    url = tile_url(app.state.settings, theme, z, x, y)
    try:
        response = await app.state.client.get(url)
    except httpx.HTTPError as exc:
        raise UpstreamError(str(exc)) from exc
    if response.status_code != 200 or not response.content.startswith(PNG):
        raise UpstreamError(f"upstream status {response.status_code}")
    return response.content


async def fetch_tile_bytes(app, theme: str, z: int, x: int, y: int) -> bytes:
    stored = cache_theme(theme)
    cached = app.state.cache.get_tile(stored, z, x, y)
    if cached:
        return cached
    if theme == "dark":
        light = await fetch_tile_bytes(app, "light", z, x, y)
        data = await asyncio.to_thread(automotive_dark, light)
    else:
        source = "topo" if theme == "topo" else "light"
        data = await _download_tile(app, source, z, x, y)
    app.state.cache.put_tile(stored, z, x, y, data)
    return data
