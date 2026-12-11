"""Nominatim and Overpass normalization. Author: yangrandeza. MIT License."""

from __future__ import annotations

import json
from typing import Any

import httpx
from fastapi import HTTPException

from app.geo import haversine_m
from app.instructions import normalize_lang

FOOD = {"restaurant", "cafe", "fast_food", "food_court", "bar", "pub", "ice_cream"}
HEALTH = {"hospital", "pharmacy", "clinic", "doctors", "dentist"}
TOURISM = {"attraction", "museum", "viewpoint", "hotel", "gallery", "theme_park", "information"}
CATEGORIES = ("fuel", "food", "tourism", "health", "parking")

NOMINATIM_LANG = {
    "pt-BR": "pt-BR,pt,en",
    "en": "en",
    "es": "es,en",
    "fr": "fr,en",
    "de": "de,en",
    "zh-Hans": "zh-CN,zh,en",
    "ja": "ja,en",
}

FILTERS = {
    "fuel": ('["amenity"="fuel"]',),
    "food": ('["amenity"~"^(restaurant|cafe|fast_food|food_court|bar|pub)$"]',),
    "health": ('["amenity"~"^(hospital|pharmacy|clinic|doctors|dentist)$"]',),
    "parking": ('["amenity"="parking"]',),
    "tourism": (
        '["tourism"~"^(attraction|museum|viewpoint|hotel|gallery|theme_park)$"]',
        '["amenity"~"^(hotel|museum)$"]',
    ),
}


class UpstreamError(Exception):
    pass


def category_of(tags: dict[str, Any]) -> str | None:
    amenity = str(tags.get("amenity") or "")
    tourism = str(tags.get("tourism") or "")
    if amenity == "fuel":
        return "fuel"
    if amenity in FOOD:
        return "food"
    if amenity in HEALTH:
        return "health"
    if amenity == "parking":
        return "parking"
    if tourism in TOURISM or amenity in {"hotel", "museum"}:
        return "tourism"
    return None


def _address(tags: dict[str, Any]) -> str:
    parts = [
        tags.get("addr:housenumber"),
        tags.get("addr:street"),
        tags.get("addr:city") or tags.get("addr:suburb"),
        tags.get("addr:postcode"),
    ]
    return ", ".join(str(part) for part in parts if part)


def parse_overpass(payload: dict[str, Any], wanted: str | None = None) -> list[dict[str, Any]]:
    results = []
    for element in payload.get("elements") or []:
        tags = element.get("tags") or {}
        if not isinstance(tags, dict):
            continue
        category = category_of(tags)
        if category is None:
            continue
        if wanted and category != wanted:
            continue
        if element.get("type") == "node":
            lat, lon = element.get("lat"), element.get("lon")
        else:
            center = element.get("center") or {}
            lat, lon = center.get("lat"), center.get("lon")
        if lat is None or lon is None:
            continue
        name = tags.get("name") or tags.get("brand") or tags.get("operator") or ""
        osm_id = f"{element.get('type', '')}/{element.get('id', '')}"
        results.append(
            {
                "id": osm_id,
                "name": str(name),
                "category": category,
                "address": _address(tags),
                "lat": float(lat),
                "lon": float(lon),
            }
        )
    return results


def _around_query(category: str, lat: float, lon: float, radius: int) -> str:
    lines = []
    for selector in FILTERS[category]:
        lines.append(f'  node{selector}(around:{radius},{lat},{lon});')
        lines.append(f'  way{selector}(around:{radius},{lat},{lon});')
    return "[out:json][timeout:25];\n(\n" + "\n".join(lines) + "\n);\nout center 40;"


def bbox_query(south: float, west: float, north: float, east: float) -> str:
    box = f"({south},{west},{north},{east})"
    lines = []
    for selectors in FILTERS.values():
        for selector in selectors:
            lines.append(f"  node{selector}{box};")
            lines.append(f"  way{selector}{box};")
    return "[out:json][timeout:40];\n(\n" + "\n".join(lines) + "\n);\nout center 300;"


def _cache_key(prefix: str, payload: dict) -> str:
    return prefix + ":" + json.dumps(payload, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def _round(value: float | None) -> float | None:
    if value is None:
        return None
    return round(float(value), 3)


async def _get_json(client: httpx.AsyncClient, url: str, *, params=None, content=None) -> Any:
    try:
        if content is None:
            response = await client.get(url, params=params)
        else:
            response = await client.post(url, content=content, headers={"Content-Type": "text/plain; charset=utf-8"})
    except httpx.HTTPError as exc:
        raise UpstreamError(str(exc)) from exc
    if response.status_code >= 400:
        raise UpstreamError(f"upstream status {response.status_code}")
    try:
        return response.json()
    except json.JSONDecodeError as exc:
        raise UpstreamError("upstream returned invalid JSON") from exc


def normalize_nominatim(item: dict[str, Any]) -> dict[str, Any] | None:
    display = str(item.get("display_name") or "").strip()
    name = str(item.get("name") or "").strip()
    if not name and display:
        name = display.split(",")[0].strip()
    try:
        lat = float(item["lat"])
        lon = float(item["lon"])
    except (KeyError, TypeError, ValueError):
        return None
    category = item.get("category") or item.get("class") or item.get("type") or ""
    place_id = item.get("place_id")
    if place_id is None:
        place_id = item.get("osm_id") or f"{lat:.5f},{lon:.5f}"
    return {
        "id": str(place_id),
        "name": name or display,
        "category": str(category),
        "address": display,
        "lat": lat,
        "lon": lon,
    }


async def search_places(app, q: str, lat: float | None, lon: float | None, limit: int, lang: str | None):
    code = normalize_lang(lang)
    key = _cache_key(
        "search",
        {"q": q.strip().lower(), "lat": _round(lat), "lon": _round(lon), "limit": limit, "lang": code},
    )
    cached = app.state.cache.get_json(key)
    if cached is not None:
        return cached
    params = {
        "q": q,
        "format": "jsonv2",
        "addressdetails": 1,
        "limit": limit,
        "accept-language": NOMINATIM_LANG[code],
    }
    if lat is not None and lon is not None:
        delta = 0.45
        params["viewbox"] = f"{lon - delta},{lat + delta},{lon + delta},{lat - delta}"
        params["bounded"] = 0
    payload = await _get_json(app.state.client, app.state.settings.nominatim_url + "/search", params=params)
    if isinstance(payload, dict):
        raw_items = payload.get("features") or payload.get("results") or []
    else:
        raw_items = payload or []
    results = []
    for item in raw_items:
        if not isinstance(item, dict):
            continue
        place = normalize_nominatim(item)
        if place:
            results.append(place)
    app.state.cache.put_json(key, results, app.state.settings.search_cache_ttl_s)
    return results


async def search_pois(app, lat: float, lon: float, radius: int, category: str, limit: int):
    if category not in CATEGORIES:
        raise HTTPException(status_code=400, detail="unknown category")
    key = _cache_key(
        "poi",
        {"lat": _round(lat), "lon": _round(lon), "radius": int(radius), "category": category, "limit": limit},
    )
    cached = app.state.cache.get_json(key)
    if cached is not None:
        return cached
    query = _around_query(category, lat, lon, radius)
    payload = await _get_json(app.state.client, app.state.settings.overpass_url, content=query.encode("utf-8"))
    if not isinstance(payload, dict):
        raise UpstreamError("unexpected overpass payload")
    places = parse_overpass(payload, category)
    for place in places:
        place["distance_m"] = round(haversine_m(lat, lon, place["lat"], place["lon"]), 1)
    places.sort(key=lambda place: place["distance_m"])
    places = places[:limit]
    app.state.cache.put_json(key, places, app.state.settings.poi_cache_ttl_s)
    return places


def route_query(points: list[tuple[float, float]], radius: int, categories: tuple[str, ...]) -> str:
    coords = ",".join(f"{lat:.5f},{lon:.5f}" for lat, lon in points)
    lines = []
    for category in categories:
        for selector in FILTERS[category]:
            lines.append(f"  node{selector}(around:{radius},{coords});")
            lines.append(f"  way{selector}(around:{radius},{coords});")
    return "[out:json][timeout:60];\n(\n" + "\n".join(lines) + "\n);\nout center 1500;"


async def pois_along_route(
    app,
    points: list[tuple[float, float]],
    radius: int = 1200,
    categories: tuple[str, ...] = ("fuel",),
) -> list[dict[str, Any]]:
    """Places (fuel stations by default) along a route polyline, for long-trip packs."""
    if len(points) < 2:
        return []
    query = route_query(points, radius, categories).encode("utf-8")
    try:
        response = await app.state.client.post(
            app.state.settings.overpass_url,
            content=query,
            headers={"Content-Type": "text/plain; charset=utf-8"},
            timeout=httpx.Timeout(75.0, connect=10.0),
        )
    except httpx.HTTPError as exc:
        raise UpstreamError(str(exc)) from exc
    if response.status_code >= 400:
        raise UpstreamError(f"upstream status {response.status_code}")
    try:
        payload = response.json()
    except ValueError as exc:
        raise UpstreamError("upstream returned invalid JSON") from exc
    if not isinstance(payload, dict):
        return []
    return parse_overpass(payload)[:1500]


async def pois_in_bbox(app, south: float, west: float, north: float, east: float) -> list[dict[str, Any]]:
    query = bbox_query(south, west, north, east)
    payload = await _get_json(app.state.client, app.state.settings.overpass_url, content=query.encode("utf-8"))
    if not isinstance(payload, dict):
        return []
    return parse_overpass(payload)[:1500]
