"""Runtime settings loaded from the environment. Author: yangrandeza. MIT License."""

from __future__ import annotations

import os
from dataclasses import dataclass

from app import __version__


def _text(name: str, default: str) -> str:
    value = os.environ.get(name)
    if value is None or not value.strip():
        return default
    return value


def _float(name: str, default: float) -> float:
    raw = os.environ.get(name)
    if raw is None or not raw.strip():
        return default
    return float(raw)


def _int(name: str, default: int) -> int:
    raw = os.environ.get(name)
    if raw is None or not raw.strip():
        return default
    return int(raw)


OSM_TILE_URL = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
TOPO_TILE_URL = "https://tile.opentopomap.org/{z}/{x}/{y}.png"
DEFAULT_TILE_USER_AGENT = "Maps3/1.2.3 (+https://github.com/yangrandeza/Maps3)"


def _open_tile_url(name: str, default: str) -> str:
    value = _text(name, default)
    if "carto" in value.lower():
        return default
    return value


@dataclass(frozen=True)
class Settings:
    version: str = __version__
    password: str = ""
    data_dir: str = "/data"
    tile_cache_max_mb: float = 512.0
    light_tile_url: str = OSM_TILE_URL
    topo_tile_url: str = TOPO_TILE_URL
    tile_user_agent: str = DEFAULT_TILE_USER_AGENT
    nominatim_url: str = "https://nominatim.openstreetmap.org"
    overpass_url: str = "https://overpass-api.de/api/interpreter"
    osrm_url: str = "https://router.project-osrm.org"
    max_pack_tiles: int = 12000
    route_pack_max_tiles: int = 5000
    pack_retry_delay_ms: int = 800
    graph_max_span_deg: float = 0.5
    pack_tile_delay_ms: int = 250
    tile_estimate_bytes: int = 18000
    search_cache_ttl_s: int = 3600
    poi_cache_ttl_s: int = 3600

    @staticmethod
    def from_env() -> Settings:
        return Settings(
            password=_text("MAPS3_PASSWORD", "").strip(),
            data_dir=_text("DATA_DIR", "/data"),
            tile_cache_max_mb=_float("TILE_CACHE_MAX_MB", 512.0),
            light_tile_url=_open_tile_url("LIGHT_TILE_URL", OSM_TILE_URL),
            topo_tile_url=_open_tile_url("TOPO_TILE_URL", TOPO_TILE_URL),
            tile_user_agent=_text("TILE_USER_AGENT", DEFAULT_TILE_USER_AGENT),
            nominatim_url=_text("NOMINATIM_URL", "https://nominatim.openstreetmap.org").rstrip("/"),
            overpass_url=_text("OVERPASS_URL", "https://overpass-api.de/api/interpreter"),
            osrm_url=_text("OSRM_URL", "https://router.project-osrm.org").rstrip("/"),
            max_pack_tiles=max(1, _int("MAX_PACK_TILES", 12000)),
            route_pack_max_tiles=max(200, _int("ROUTE_PACK_MAX_TILES", 5000)),
            pack_retry_delay_ms=max(0, _int("PACK_RETRY_DELAY_MS", 800)),
            graph_max_span_deg=max(0.01, _float("GRAPH_MAX_SPAN_DEG", 0.5)),
            pack_tile_delay_ms=max(0, _int("PACK_TILE_DELAY_MS", 250)),
            tile_estimate_bytes=max(1, _int("TILE_ESTIMATE_BYTES", 18000)),
            search_cache_ttl_s=max(0, _int("SEARCH_CACHE_TTL_S", 3600)),
            poi_cache_ttl_s=max(0, _int("POI_CACHE_TTL_S", 3600)),
        )

    @property
    def cache_dir(self) -> str:
        return os.path.join(self.data_dir, "cache")

    @property
    def packs_dir(self) -> str:
        return os.path.join(self.data_dir, "packs")

    @property
    def tile_cache_max_bytes(self) -> int:
        return max(1, int(self.tile_cache_max_mb * 1024 * 1024))
