"""Request bodies. Author: yangrandeza. MIT License."""

from __future__ import annotations

from pydantic import BaseModel, Field


class LatLon(BaseModel):
    lat: float
    lon: float


class RouteIn(BaseModel):
    origin: LatLon
    destination: LatLon
    waypoints: list[LatLon] = Field(default_factory=list)
    profile: str = "driving"
    avoid: list[str] = Field(default_factory=list)
    lang: str = "en"


class PackIn(BaseModel):
    title: str = "Pack"
    bbox: list[float] | None = None
    route_points: list[list[float]] | None = None
    corridor_km: float = 2
    min_zoom: int = 12
    max_zoom: int = 15
    themes: list[str] = Field(default_factory=lambda: ["light"])
    include_pois: bool = True
