"""Tile math, distances, and sunrise/sunset. Author: yangrandeza. MIT License.

The daytime helper is mirrored by ios/M3SunCalc.m. Keep the two in step.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from datetime import datetime, timezone

MAX_LAT = 85.05112878
EARTH_RADIUS_M = 6371000.0


def clamp_lat(lat: float) -> float:
    return max(-MAX_LAT, min(MAX_LAT, lat))


def tile_xy(lat: float, lon: float, zoom: int) -> tuple[int, int]:
    lat = clamp_lat(lat)
    lon = max(-180.0, min(180.0, lon))
    n = 1 << zoom
    x = int((lon + 180.0) / 360.0 * n)
    if x >= n:
        x = n - 1
    if x < 0:
        x = 0
    lat_rad = math.radians(lat)
    y = int((1.0 - math.log(math.tan(lat_rad) + (1.0 / math.cos(lat_rad))) / math.pi) / 2.0 * n)
    if y < 0:
        y = 0
    if y >= n:
        y = n - 1
    return x, y


def bbox_tile_count(west: float, south: float, east: float, north: float, min_zoom: int, max_zoom: int) -> int:
    total = 0
    for zoom in range(min_zoom, max_zoom + 1):
        x0, y_south = tile_xy(south, west, zoom)
        x1, y_north = tile_xy(north, east, zoom)
        total += (abs(x1 - x0) + 1) * (abs(y_south - y_north) + 1)
    return total


def iter_bbox_tiles(west: float, south: float, east: float, north: float, min_zoom: int, max_zoom: int):
    for zoom in range(min_zoom, max_zoom + 1):
        x0, y_south = tile_xy(south, west, zoom)
        x1, y_north = tile_xy(north, east, zoom)
        for x in range(min(x0, x1), max(x0, x1) + 1):
            for y in range(min(y_south, y_north), max(y_south, y_north) + 1):
                yield zoom, x, y


def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(min(1.0, math.sqrt(a)))


def meters_per_tile(lat: float, zoom: int) -> float:
    return abs(math.cos(math.radians(lat))) * 40075016.68557849 / float(1 << zoom)


def densify(points: list[tuple[float, float]], step_m: float) -> list[tuple[float, float]]:
    if len(points) < 2:
        return list(points)
    out = [points[0]]
    for start, end in zip(points, points[1:]):
        dist = haversine_m(start[0], start[1], end[0], end[1])
        if dist <= step_m:
            out.append(end)
            continue
        steps = max(1, int(math.ceil(dist / step_m)))
        for index in range(1, steps + 1):
            t = index / steps
            out.append((start[0] + (end[0] - start[0]) * t, start[1] + (end[1] - start[1]) * t))
    return out


def corridor_bbox(points: list[tuple[float, float]], corridor_km: float) -> list[float]:
    lats = [point[0] for point in points]
    lons = [point[1] for point in points]
    mid = sum(lats) / len(lats)
    dlat = corridor_km / 110.574
    dlon = corridor_km / max(1.0, 111.320 * math.cos(math.radians(mid)))
    return [
        max(-180.0, min(lons) - dlon),
        max(-MAX_LAT, min(lats) - dlat),
        min(180.0, max(lons) + dlon),
        min(MAX_LAT, max(lats) + dlat),
    ]


def corridor_tiles(
    points: list[tuple[float, float]],
    corridor_m: float,
    min_zoom: int,
    max_zoom: int,
    limit: int,
) -> set[tuple[int, int, int]] | None:
    """Return tile coordinates, or None when the corridor is over `limit`."""
    tiles: set[tuple[int, int, int]] = set()
    mean_lat = sum(point[0] for point in points) / len(points)
    for zoom in range(min_zoom, max_zoom + 1):
        step = max(50.0, meters_per_tile(mean_lat, zoom) / 2.0)
        n = 1 << zoom
        for lat, lon in densify(points, step):
            radius = int(math.ceil(corridor_m / max(meters_per_tile(lat, zoom), 1.0)))
            if radius > 64:
                return None
            cx, cy = tile_xy(lat, lon, zoom)
            for dx in range(-radius, radius + 1):
                for dy in range(-radius, radius + 1):
                    if dx * dx + dy * dy > (radius * radius + radius):
                        continue
                    x = cx + dx
                    y = cy + dy
                    if 0 <= x < n and 0 <= y < n:
                        tiles.add((zoom, x, y))
                        if len(tiles) > limit:
                            return None
    return tiles


def _positive_mod(value: float, divisor: float) -> float:
    result = math.fmod(value, divisor)
    if result < 0:
        result += divisor
    return result


def _sun_ut_hours(lat: float, lon: float, year_day: int, rising: bool) -> tuple[float | None, str]:
    """USNO sunrise algorithm. Returns UTC hours, or (None, 'day'|'night') at the poles."""
    lng_hour = lon / 15.0
    t = year_day + (((6.0 if rising else 18.0) - lng_hour) / 24.0)
    mean = (0.9856 * t) - 3.289
    ecliptic = _positive_mod(
        mean
        + (1.916 * math.sin(math.radians(mean)))
        + (0.020 * math.sin(math.radians(2.0 * mean)))
        + 282.634,
        360.0,
    )
    # Keep tan() away from the asymptotes at 90 and 270 degrees.
    safe = ecliptic
    quadrant_edge = safe % 90.0
    if quadrant_edge < 0.01 or quadrant_edge > 89.99:
        safe = _positive_mod(safe + 0.05, 360.0)
    right_asc = math.degrees(math.atan(0.91764 * math.tan(math.radians(safe))))
    l_quad = math.floor(safe / 90.0) * 90.0
    ra_quad = math.floor(right_asc / 90.0) * 90.0
    right_asc = _positive_mod(right_asc + (l_quad - ra_quad), 360.0) / 15.0
    sin_dec = 0.39782 * math.sin(math.radians(ecliptic))
    sin_dec = max(-1.0, min(1.0, sin_dec))
    cos_dec = math.cos(math.asin(sin_dec))
    lat_rad = math.radians(lat)
    cos_lat = math.cos(lat_rad)
    if abs(cos_lat) < 1e-6:
        cos_lat = 1e-6 if cos_lat >= 0 else -1e-6
    cos_h = (math.cos(math.radians(90.833)) - (sin_dec * math.sin(lat_rad))) / (cos_dec * cos_lat)
    if cos_h > 1:
        return None, "night"
    if cos_h < -1:
        return None, "day"
    acos_h = math.degrees(math.acos(max(-1.0, min(1.0, cos_h))))
    hour_angle = (360.0 - acos_h) if rising else acos_h
    hour_angle /= 15.0
    local = hour_angle + right_asc - (0.06571 * t) - 6.622
    return _positive_mod(local - lng_hour, 24.0), "ok"


def is_daytime(lat: float, lon: float, moment: datetime) -> bool:
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=timezone.utc)
    else:
        moment = moment.astimezone(timezone.utc)
    year_day = moment.timetuple().tm_yday
    rise, rise_state = _sun_ut_hours(lat, lon, year_day, True)
    sunset, set_state = _sun_ut_hours(lat, lon, year_day, False)
    if rise_state == "day" or set_state == "day":
        return True
    if rise_state == "night" or set_state == "night":
        return False
    if rise is None or sunset is None:
        return 7.0 <= (moment.hour + moment.minute / 60.0) < 19.0
    hour = moment.hour + moment.minute / 60.0 + moment.second / 3600.0
    if rise <= sunset:
        return rise <= hour <= sunset
    return hour >= rise or hour <= sunset


@dataclass
class TilePlan:
    count: int
    bbox: list[float]
    tiles: list[tuple[int, int, int]] | None
    over_limit: bool
    min_zoom: int
    max_zoom: int
    themes: list[str]
    info: dict | None = None


def plan_tiles(
    *,
    bbox: list[float] | None,
    route_points: list[tuple[float, float]] | None,
    corridor_km: float,
    min_zoom: int,
    max_zoom: int,
    themes: list[str],
    max_tiles: int,
    materialize: bool,
) -> TilePlan:
    theme_count = len(themes)
    if route_points:
        box = corridor_bbox(route_points, corridor_km)
        positions = corridor_tiles(route_points, corridor_km * 1000.0, min_zoom, max_zoom, max_tiles // theme_count)
        if positions is None:
            return TilePlan(max_tiles + 1, box, None, True, min_zoom, max_zoom, themes)
        count = len(positions) * theme_count
        tiles = sorted(positions) if materialize and count <= max_tiles else None
        return TilePlan(count, box, tiles, count > max_tiles, min_zoom, max_zoom, themes)

    assert bbox is not None
    west, south, east, north = bbox
    count = bbox_tile_count(west, south, east, north, min_zoom, max_zoom) * theme_count
    over = count > max_tiles
    tiles = None
    if materialize and not over:
        tiles = list(iter_bbox_tiles(west, south, east, north, min_zoom, max_zoom))
    return TilePlan(count, [west, south, east, north], tiles, over, min_zoom, max_zoom, themes)


# ---------------------------------------------------------------------------
# Route-aware helpers (v1.2.3): buffers, disks, and inferred maneuver points.
# ---------------------------------------------------------------------------

WORLD_M = 40075016.68557849


def tile_bounds(zoom: int, x: int, y: int) -> tuple[float, float, float, float]:
    """Return (west, south, east, north) of a slippy-map tile."""
    n = float(1 << zoom)
    west = x / n * 360.0 - 180.0
    east = (x + 1) / n * 360.0 - 180.0
    north = math.degrees(math.atan(math.sinh(math.pi * (1.0 - 2.0 * y / n))))
    south = math.degrees(math.atan(math.sinh(math.pi * (1.0 - 2.0 * (y + 1) / n))))
    return west, south, east, north


def path_length_m(points: list[tuple[float, float]]) -> float:
    return sum(haversine_m(a[0], a[1], b[0], b[1]) for a, b in zip(points, points[1:]))


def _box_tiles(lat: float, lon: float, radius_m: float, zoom: int, out: set) -> None:
    dlat = radius_m / 110574.0
    dlon = radius_m / max(1.0, 111320.0 * math.cos(math.radians(clamp_lat(lat))))
    x0, y0 = tile_xy(lat + dlat, lon - dlon, zoom)
    x1, y1 = tile_xy(lat - dlat, lon + dlon, zoom)
    for x in range(min(x0, x1), max(x0, x1) + 1):
        for y in range(min(y0, y1), max(y0, y1) + 1):
            out.add((zoom, x, y))


def buffer_tiles(
    points: list[tuple[float, float]],
    radius_m: float,
    zoom: int,
    limit: int | None = None,
) -> set[tuple[int, int, int]] | None:
    """Every tile at 'zoom' within 'radius_m' of the polyline (continuous, no gaps).

    Returns None when the set grows past 'limit'.
    """
    tiles: set[tuple[int, int, int]] = set()
    if not points:
        return tiles
    max_abs_lat = min(85.0, max(abs(point[0]) for point in points))
    tile_m = WORLD_M / float(1 << zoom) * max(0.05, math.cos(math.radians(max_abs_lat)))
    step = max(20.0, tile_m * 0.45)
    for lat, lon in densify(points, step):
        _box_tiles(lat, lon, radius_m, zoom, tiles)
        if limit is not None and len(tiles) > limit:
            return None
    return tiles


def disk_tiles(lat: float, lon: float, radius_m: float, zoom: int) -> set[tuple[int, int, int]]:
    """Tiles at 'zoom' whose area touches a circle of 'radius_m' around (lat, lon)."""
    box: set[tuple[int, int, int]] = set()
    _box_tiles(lat, lon, radius_m, zoom, box)
    out: set[tuple[int, int, int]] = set()
    for tile in box:
        west, south, east, north = tile_bounds(*tile)
        near_lat = min(max(lat, south), north)
        near_lon = min(max(lon, west), east)
        if haversine_m(lat, lon, near_lat, near_lon) <= radius_m:
            out.add(tile)
    if not out:
        out.add((zoom, *tile_xy(lat, lon, zoom)))
    return out


def bearing_deg(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    p1 = math.radians(lat1)
    p2 = math.radians(lat2)
    dl = math.radians(lon2 - lon1)
    x = math.sin(dl) * math.cos(p2)
    y = math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl)
    return (math.degrees(math.atan2(x, y)) + 360.0) % 360.0


def infer_turn_points(
    points: list[tuple[float, float]],
    window_m: float = 150.0,
    min_turn_deg: float = 35.0,
    spacing_m: float = 350.0,
    limit: int = 400,
) -> list[tuple[float, float]]:
    """Fallback maneuver finder for clients that only send the route geometry.

    Marks vertices where the heading changes sharply (turns, roundabouts, ramps),
    keeps the strongest one within 'spacing_m', and always adds both endpoints.
    """
    count = len(points)
    if count == 0:
        return []
    if count < 3:
        return [points[0], points[-1]]
    cum = [0.0]
    for a, b in zip(points, points[1:]):
        cum.append(cum[-1] + haversine_m(a[0], a[1], b[0], b[1]))
    candidates: list[tuple[float, int]] = []
    back = 0
    ahead = 1
    for index in range(1, count - 1):
        while back < index - 1 and cum[index] - cum[back + 1] >= window_m:
            back += 1
        if ahead <= index:
            ahead = index + 1
        while ahead < count - 1 and cum[ahead] - cum[index] < window_m:
            ahead += 1
        a = points[back]
        b = points[index]
        c = points[ahead]
        if haversine_m(a[0], a[1], b[0], b[1]) < 5 or haversine_m(b[0], b[1], c[0], c[1]) < 5:
            continue
        b1 = bearing_deg(a[0], a[1], b[0], b[1])
        b2 = bearing_deg(b[0], b[1], c[0], c[1])
        diff = abs((b2 - b1 + 540.0) % 360.0 - 180.0)
        if diff >= min_turn_deg:
            candidates.append((diff, index))
    candidates.sort(reverse=True)
    chosen: list[int] = []
    for _diff, index in candidates:
        if all(abs(cum[index] - cum[other]) >= spacing_m for other in chosen):
            chosen.append(index)
            if len(chosen) >= limit:
                break
    chosen.sort()
    return [points[0]] + [points[index] for index in chosen] + [points[-1]]
