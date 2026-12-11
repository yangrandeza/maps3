"""Shared API fixtures. Author: yangrandeza. MIT License."""

from __future__ import annotations

import struct
import zlib
from contextlib import asynccontextmanager

import httpx

from app.main import create_app, init_app, shutdown_app


def make_png() -> bytes:
    raw = b"\x00" + b"\xff\x00\x00\xff"
    ihdr = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0)

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


PNG = make_png()

NOMINATIM = [
    {
        "place_id": 99,
        "name": "Paulista",
        "display_name": "Avenida Paulista, Sao Paulo, Brazil",
        "lat": "-23.561",
        "lon": "-46.656",
        "category": "highway",
        "type": "primary",
    }
]

OVERPASS = {
    "elements": [
        {
            "type": "node",
            "id": 42,
            "lat": -23.55,
            "lon": -46.63,
            "tags": {
                "amenity": "cafe",
                "name": "Central Cafe",
                "addr:street": "Rua Augusta",
                "addr:city": "Sao Paulo",
            },
        },
        {
            "type": "way",
            "id": 99,
            "center": {"lat": -23.56, "lon": -46.64},
            "tags": {
                "amenity": "fuel",
                "name": "Posto Central",
                "addr:street": "Rua da Consolacao",
                "addr:city": "Sao Paulo",
            },
        },
    ]
}

OSRM = {
    "code": "Ok",
    "routes": [
        {
            "distance": 1500.2,
            "duration": 180.5,
            "geometry": {"type": "LineString", "coordinates": [[-46.63, -23.55], [-46.64, -23.56]]},
            "legs": [
                {
                    "steps": [
                        {
                            "distance": 40,
                            "duration": 8,
                            "name": "Rua Augusta",
                            "maneuver": {"type": "depart", "modifier": "right", "location": [-46.63, -23.55]},
                        },
                        {
                            "distance": 1460.2,
                            "duration": 172.5,
                            "name": "Rua Augusta",
                            "maneuver": {
                                "type": "turn",
                                "modifier": "left",
                                "location": [-46.635, -23.552],
                                "exit": 2,
                            },
                        },
                        {
                            "distance": 0,
                            "duration": 0,
                            "name": "",
                            "maneuver": {"type": "arrive", "modifier": "left", "location": [-46.64, -23.56]},
                        },
                    ]
                }
            ],
        }
    ],
}


def respond(request: httpx.Request, png: bytes = PNG) -> httpx.Response:
    path = request.url.path
    if request.method == "POST":
        return httpx.Response(200, json=OVERPASS)
    if "/route/" in path:
        return httpx.Response(200, json=OSRM)
    if path.endswith("/search"):
        return httpx.Response(200, json=NOMINATIM)
    if path.endswith(".png"):
        return httpx.Response(200, content=png, headers={"Content-Type": "image/png"})
    return httpx.Response(599, text=f"unexpected upstream {request.method} {request.url}")


@asynccontextmanager
async def running(tmp_path, monkeypatch, handler=None, **env):
    monkeypatch.setenv("DATA_DIR", str(tmp_path))
    monkeypatch.setenv("PACK_TILE_DELAY_MS", "0")
    monkeypatch.setenv("PACK_RETRY_DELAY_MS", "0")
    for key, value in env.items():
        monkeypatch.setenv(key, "" if value is None else str(value))
    log = []

    def default_handler(request: httpx.Request) -> httpx.Response:
        log.append(request)
        return respond(request)

    app = create_app()
    app.state.transport = httpx.MockTransport(handler or default_handler)
    app.state.upstream_log = log
    await init_app(app)
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://maps3.test") as client:
        yield client, app
    await shutdown_app(app)
