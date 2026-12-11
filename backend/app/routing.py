"""OSRM route normalization. Author: yangrandeza. MIT License."""

from __future__ import annotations

import httpx
from fastapi import HTTPException

from app.instructions import build_instruction, normalize_lang
from app.models import LatLon, RouteIn
from app.places import UpstreamError

AVOID = {
    "tolls": "toll",
    "toll": "toll",
    "highways": "motorway",
    "highway": "motorway",
    "motorway": "motorway",
    "ferries": "ferry",
    "ferry": "ferry",
}


def _simplify(points: list[list[float]], limit: int) -> list[list[float]]:
    if len(points) <= limit or limit < 2:
        return points
    step = (len(points) - 1) / (limit - 1)
    chosen = []
    for index in range(limit):
        chosen.append(points[min(len(points) - 1, int(round(index * step)))])
    chosen[0] = points[0]
    chosen[-1] = points[-1]
    return chosen


def _check(point: LatLon) -> None:
    if not (-90.0 <= point.lat <= 90.0 and -180.0 <= point.lon <= 180.0):
        raise HTTPException(status_code=400, detail="invalid coordinate")


def parse_osrm(payload: dict, lang: str) -> dict:
    if payload.get("code") != "Ok":
        message = payload.get("message") or payload.get("code") or "no route"
        raise UpstreamError(str(message))
    routes = payload.get("routes") or []
    if not routes:
        raise UpstreamError("no route")
    route = routes[0]
    geometry = []
    for pair in (route.get("geometry") or {}).get("coordinates") or []:
        if not isinstance(pair, (list, tuple)) or len(pair) < 2:
            continue
        geometry.append([round(float(pair[1]), 6), round(float(pair[0]), 6)])
    geometry = _simplify(geometry, 4000)
    steps = []
    for leg in route.get("legs") or []:
        for step in leg.get("steps") or []:
            maneuver = step.get("maneuver") or {}
            location = maneuver.get("location") or []
            if not isinstance(location, (list, tuple)) or len(location) < 2:
                continue
            name = step.get("name") or ""
            kind = maneuver.get("type") or "continue"
            modifier = maneuver.get("modifier") or ""
            exit_number = maneuver.get("exit")
            steps.append(
                {
                    "maneuver": kind,
                    "modifier": modifier or "",
                    "name": name,
                    "distance_m": round(float(step.get("distance") or 0), 1),
                    "duration_s": round(float(step.get("duration") or 0), 1),
                    "instruction": build_instruction(kind, modifier, name, lang, exit_number),
                    "location": [round(float(location[1]), 6), round(float(location[0]), 6)],
                }
            )
    return {
        "distance_m": round(float(route.get("distance") or 0), 1),
        "duration_s": round(float(route.get("duration") or 0), 1),
        "geometry": geometry,
        "steps": steps,
    }


async def build_route(app, body: RouteIn) -> dict:
    if body.profile.strip().lower() != "driving":
        raise HTTPException(status_code=400, detail="profile must be driving")
    points = [body.origin, *body.waypoints, body.destination]
    for point in points:
        _check(point)
    coord = ";".join(f"{point.lon},{point.lat}" for point in points)
    excludes = []
    for flag in body.avoid:
        mapped = AVOID.get(str(flag).strip().lower())
        if mapped and mapped not in excludes:
            excludes.append(mapped)
    params = {"overview": "full", "geometries": "geojson", "steps": "true", "alternatives": "false"}
    if excludes:
        params["exclude"] = ",".join(excludes)
    url = f"{app.state.settings.osrm_url}/route/v1/driving/{coord}"
    try:
        response = await app.state.client.get(url, params=params)
        if response.status_code >= 400 and excludes:
            params.pop("exclude", None)
            response = await app.state.client.get(url, params=params)
    except httpx.HTTPError as exc:
        raise UpstreamError(str(exc)) from exc
    if response.status_code >= 400:
        raise UpstreamError(f"upstream status {response.status_code}")
    try:
        payload = response.json()
    except ValueError as exc:
        raise UpstreamError("upstream returned invalid JSON") from exc
    return parse_osrm(payload, normalize_lang(body.lang))
