"""Adaptive multi-resolution tile planner for route packs. Author: yangrandeza. MIT License.

A route pack is never rejected for size. Instead the planner mixes layers:

* overview (z6 up to the corridor's lowest zoom) so the whole trip is visible offline;
* a continuous highway corridor at the highest zoom tier that fits the budget;
* street-level zones (z14-z15 by default) around the origin and destination;
* street-level zones around every maneuver (turns, roundabouts, ramps, forks, exits).

When the budget is tight (continental routes with hundreds of maneuvers) the planner
steps the corridor down a tier, then shrinks the maneuver radius, and finally keeps
as many maneuvers as fit (spread evenly) while the endpoints stay at full detail.
The iOS app overzooms parent tiles, so lower corridor zooms never show blank squares.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from app.geo import buffer_tiles, disk_tiles, haversine_m, infer_turn_points, path_length_m

Tile = tuple[int, int, int]

OVERVIEW_MIN_ZOOM = 6
OVERVIEW_RADIUS_M = 3000.0
MIN_DETAIL_ZOOM = 12
MAX_DETAIL_ZOOM = 16
MANEUVER_DEDUPE_M = 120.0
# A street-level (z15) corridor along the whole route only for short trips; longer trips
# keep z15 for the endpoints and maneuvers and overzoom z14 on open highway.
FULL_DETAIL_CORRIDOR_KM = 100.0

# (corridor_low, corridor_high, maneuver_radius_m, endpoint_radius_m), best first.
OPTIONS: tuple[tuple[int, int, float, float], ...] = (
    (11, 15, 1200.0, 4000.0),
    (11, 14, 1200.0, 4000.0),
    (11, 14, 800.0, 4000.0),
    (11, 13, 1200.0, 4000.0),
    (11, 13, 800.0, 4000.0),
    (10, 12, 1200.0, 4000.0),
    (10, 12, 800.0, 3500.0),
    (10, 12, 500.0, 3500.0),
    (10, 11, 800.0, 3500.0),
    (10, 11, 500.0, 3000.0),
    (10, 11, 350.0, 3000.0),
    (9, 10, 350.0, 2500.0),
)
# Last resort corridors when even the leanest option above is over budget.
FALLBACK_CORRIDORS: tuple[tuple[int, int], ...] = ((9, 10), (8, 9), (7, 8), (6, 7))


@dataclass
class RoutePlan:
    tiles: set[Tile]
    info: dict = field(default_factory=dict)

    @property
    def min_zoom(self) -> int:
        return min(tile[0] for tile in self.tiles)

    @property
    def max_zoom(self) -> int:
        return max(tile[0] for tile in self.tiles)


def _dedupe(points: list[tuple[float, float]], spacing_m: float) -> list[tuple[float, float]]:
    kept: list[tuple[float, float]] = []
    for point in points:
        if any(haversine_m(point[0], point[1], other[0], other[1]) < spacing_m for other in kept[-40:]):
            continue
        kept.append(point)
    return kept


def maneuver_set(
    route: list[tuple[float, float]],
    maneuvers: list[tuple[float, float]] | None,
) -> tuple[list[tuple[float, float]], str]:
    """Maneuver points without the endpoints (those get their own larger zones)."""
    if maneuvers:
        source = "client"
        raw = list(maneuvers)
    else:
        source = "inferred"
        raw = infer_turn_points(route)
    origin = route[0]
    destination = route[-1]
    inner = [
        point
        for point in raw
        if haversine_m(point[0], point[1], origin[0], origin[1]) > 300.0
        and haversine_m(point[0], point[1], destination[0], destination[1]) > 300.0
    ]
    return _dedupe(inner, MANEUVER_DEDUPE_M), source


class _Layers:
    def __init__(self, route, corridor_m: float, budget: int) -> None:
        self.route = route
        self.corridor_m = corridor_m
        self.budget = budget
        self._corridor: dict[int, set[Tile] | None] = {}
        self._overview: dict[int, set[Tile]] = {}
        self._disk: dict[tuple, set[Tile]] = {}

    def corridor(self, zoom: int) -> set[Tile] | None:
        if zoom not in self._corridor:
            self._corridor[zoom] = buffer_tiles(self.route, self.corridor_m, zoom, self.budget)
        return self._corridor[zoom]

    def overview(self, zoom: int) -> set[Tile]:
        if zoom not in self._overview:
            self._overview[zoom] = buffer_tiles(self.route, OVERVIEW_RADIUS_M, zoom) or set()
        return self._overview[zoom]

    def disk(self, point, radius: float, zoom: int) -> set[Tile]:
        key = (point, radius, zoom)
        if key not in self._disk:
            self._disk[key] = disk_tiles(point[0], point[1], radius, zoom)
        return self._disk[key]


def _base_layers(layers: _Layers, low: int, high: int, top: int, end_radius: float) -> set[Tile] | None:
    tiles: set[Tile] = set()
    for zoom in range(OVERVIEW_MIN_ZOOM, low):
        tiles |= layers.overview(zoom)
    for zoom in range(low, high + 1):
        corridor = layers.corridor(zoom)
        if corridor is None:
            return None
        tiles |= corridor
        if len(tiles) > layers.budget:
            return None
    for point in (layers.route[0], layers.route[-1]):
        for zoom in range(low, top + 1):
            tiles |= layers.disk(point, end_radius, zoom)
    return tiles


def _maneuver_zooms(high: int, top: int) -> list[int]:
    start = max(high + 1, top - 2)
    zooms = set(range(start, top + 1)) | {top - 1, top}
    return sorted(zoom for zoom in zooms if zoom <= top)


def plan_route_tiles(
    route: list[tuple[float, float]],
    maneuvers: list[tuple[float, float]] | None,
    *,
    corridor_km: float,
    max_zoom: int,
    budget: int,
) -> RoutePlan:
    if len(route) < 2:
        raise ValueError("route needs at least two points")
    top = max(MIN_DETAIL_ZOOM, min(MAX_DETAIL_ZOOM, int(max_zoom)))
    corridor_m = max(500.0, min(3000.0, float(corridor_km) * 1000.0))
    budget = max(200, int(budget))
    points, source = maneuver_set(route, maneuvers)
    layers = _Layers(route, corridor_m, budget)
    length_km = round(path_length_m(route) / 1000.0, 1)

    def finish(tiles: set[Tile], low: int, high: int, radius: float, end_radius: float, kept: int, fallback: bool):
        zoom_counts: dict[str, int] = {}
        for tile in tiles:
            zoom_counts[str(tile[0])] = zoom_counts.get(str(tile[0]), 0) + 1
        info = {
            "adaptive": True,
            "route_km": length_km,
            "corridor_zooms": [low, high],
            "corridor_m": corridor_m,
            "detail_zooms": [top - 1, top],
            "endpoint_radius_m": end_radius,
            "maneuver_radius_m": radius,
            "maneuver_source": source,
            "maneuvers_total": len(points),
            "maneuvers_detailed": kept,
            "overview_zooms": [OVERVIEW_MIN_ZOOM, max(OVERVIEW_MIN_ZOOM, low - 1)] if low > OVERVIEW_MIN_ZOOM else [],
            "budget_tiles": budget,
            "tiles_per_zoom": dict(sorted(zoom_counts.items(), key=lambda item: int(item[0]))),
            "trimmed": fallback,
        }
        return RoutePlan(tiles, info)

    for low, high, radius, end_radius in OPTIONS:
        if high > top:
            continue
        if high >= top and top >= 15 and length_km > FULL_DETAIL_CORRIDOR_KM:
            continue
        tiles = _base_layers(layers, low, high, top, end_radius)
        if tiles is None or len(tiles) > budget:
            continue
        zooms = _maneuver_zooms(high, top)
        over = False
        for point in points:
            for zoom in zooms:
                tiles |= layers.disk(point, radius, zoom)
            if len(tiles) > budget:
                over = True
                break
        if not over:
            return finish(tiles, low, high, radius, end_radius, len(points), False)

    # Nothing fit in full: keep the leanest corridor that fits, endpoints at full
    # detail, then as many maneuvers as the remaining budget allows, spread evenly.
    radius = 300.0
    end_radius = 2500.0
    for low, high in FALLBACK_CORRIDORS:
        tiles = _base_layers(layers, low, high, top, end_radius)
        if tiles is None or len(tiles) > budget:
            continue
        zooms = [top - 1, top]
        order = _spread_order(len(points))
        kept = 0
        for index in order:
            extra: set[Tile] = set()
            for zoom in zooms:
                extra |= layers.disk(points[index], radius, zoom)
            if len(tiles | extra) > budget:
                continue
            tiles |= extra
            kept += 1
        return finish(tiles, low, high, radius, end_radius, kept, True)

    # Absurd input (longer than Earth's roads): overview + endpoints only.
    tiles = set()
    for point in (route[0], route[-1]):
        for zoom in range(OVERVIEW_MIN_ZOOM, top + 1):
            tiles |= layers.disk(point, 1500.0, zoom)
    return finish(tiles, OVERVIEW_MIN_ZOOM, OVERVIEW_MIN_ZOOM, 0.0, 1500.0, 0, True)


def _spread_order(count: int) -> list[int]:
    """Indices ordered so any prefix is spread evenly along the route (bit-reversal style)."""
    if count <= 0:
        return []
    order: list[int] = []
    seen: set[int] = set()
    step = 1
    while step < count:
        step <<= 1
    while step >= 1:
        for index in range(0, count, step):
            if index not in seen:
                seen.add(index)
                order.append(index)
        step >>= 1
    return order
