"""Compact drivable road graph for .maps3pack files. Author: yangrandeza. MIT License."""

from __future__ import annotations

import asyncio
import math
import struct
from dataclasses import dataclass

from app.geo import haversine_m
from app.places import UpstreamError

HIGHWAY_SPEED_KMH = {
    "motorway": 110,
    "motorway_link": 60,
    "trunk": 90,
    "trunk_link": 50,
    "primary": 70,
    "primary_link": 40,
    "secondary": 60,
    "secondary_link": 40,
    "tertiary": 50,
    "tertiary_link": 35,
    "unclassified": 40,
    "residential": 30,
    "living_street": 15,
    "service": 20,
}
MAX_NODES = 180000
MAX_EDGES = 500000
EDGE_STRUCT = struct.Struct("<IHHHB")


@dataclass
class CompiledGraph:
    nodes: list[tuple[float, float]]
    offsets: list[int]
    edges: list[tuple[int, int, int, int, int]]
    rev_offsets: list[int]
    rev_edges: list[tuple[int, int, int, int, int]]
    streets: list[str]
    grid: bytes

    def blobs(self) -> dict[str, bytes]:
        return {
            "nodes": pack_nodes(self.nodes),
            "offsets": pack_u32(self.offsets),
            "edges": pack_edges(self.edges),
            "rev_offsets": pack_u32(self.rev_offsets),
            "rev_edges": pack_edges(self.rev_edges),
            "streets": pack_streets(self.streets),
            "grid": self.grid,
        }


def highway_query(south: float, west: float, north: float, east: float) -> str:
    pattern = "|".join(HIGHWAY_SPEED_KMH)
    box = f"({south},{west},{north},{east})"
    return (
        "[out:json][timeout:45][maxsize:16777216];\n"
        f'way["highway"~"^({pattern})$"]{box};\n'
        "out body;\n>;\nout skel qt;"
    )


def _speed_kmh(tags: dict) -> float:
    highway = str(tags.get("highway") or "")
    base = float(HIGHWAY_SPEED_KMH.get(highway, 30))
    raw = str(tags.get("maxspeed") or "").strip().lower()
    if not raw:
        return base
    number = ""
    for char in raw:
        if char.isdigit() or char == ".":
            number += char
        elif number:
            break
    if not number:
        return base
    speed = float(number)
    if "mph" in raw:
        speed *= 1.60934
    return max(5.0, min(speed, 130.0))


def _directions(tags: dict) -> tuple[bool, bool]:
    oneway = str(tags.get("oneway") or "").strip().lower()
    if oneway in {"yes", "true", "1"}:
        return True, False
    if oneway in {"-1", "reverse"}:
        return False, True
    return True, True


def compile_highways(elements: list[dict]) -> CompiledGraph | None:
    coords: dict[int, tuple[float, float]] = {}
    ways = []
    for element in elements or []:
        if not isinstance(element, dict):
            continue
        if element.get("type") == "node" and element.get("lat") is not None and element.get("lon") is not None:
            coords[int(element["id"])] = (float(element["lat"]), float(element["lon"]))
        elif element.get("type") == "way":
            tags = element.get("tags") or {}
            if str(tags.get("highway") or "") in HIGHWAY_SPEED_KMH:
                ways.append(element)
    if not ways:
        return None
    used: set[int] = set()
    for way in ways:
        for node_id in way.get("nodes") or []:
            if int(node_id) in coords:
                used.add(int(node_id))
    if len(used) < 2 or len(used) > MAX_NODES:
        return None
    ordered = sorted(used)
    index_of = {node_id: index for index, node_id in enumerate(ordered)}
    nodes = [coords[node_id] for node_id in ordered]
    streets = [""]
    street_index: dict[str, int] = {"": 0}
    outgoing: list[dict[int, tuple[int, int, int, int]]] = [dict() for _ in nodes]

    def street_id(name: str) -> int:
        if name not in street_index:
            if len(streets) >= 65535:
                return 0
            street_index[name] = len(streets)
            streets.append(name)
        return street_index[name]

    edge_count = 0
    for way in ways:
        tags = way.get("tags") or {}
        forward, backward = _directions(tags)
        speed = _speed_kmh(tags)
        name = str(tags.get("name") or "")
        sid = street_id(name)
        flags = 1 if str(tags.get("highway") or "").endswith("_link") else 0
        sequence = [int(node_id) for node_id in (way.get("nodes") or []) if int(node_id) in index_of]
        for left, right in zip(sequence, sequence[1:]):
            if left == right:
                continue
            a = index_of[left]
            b = index_of[right]
            dist = int(round(haversine_m(nodes[a][0], nodes[a][1], nodes[b][0], nodes[b][1])))
            dist = max(1, min(dist, 65535))
            time_ds = int(round(dist / (speed / 3.6) * 10.0))
            time_ds = max(1, min(time_ds, 65535))
            record = (dist, time_ds, sid, flags)
            if forward:
                previous = outgoing[a].get(b)
                if previous is None or time_ds < previous[1]:
                    if previous is None:
                        edge_count += 1
                    outgoing[a][b] = record
            if backward:
                previous = outgoing[b].get(a)
                if previous is None or time_ds < previous[1]:
                    if previous is None:
                        edge_count += 1
                    outgoing[b][a] = record
            if edge_count > MAX_EDGES:
                return None
    if edge_count == 0:
        return None
    offsets = [0]
    edges: list[tuple[int, int, int, int, int]] = []
    incoming: list[list[tuple[int, int, int, int, int]]] = [[] for _ in nodes]
    for source, bucket in enumerate(outgoing):
        for target in sorted(bucket):
            dist, time_ds, sid, flags = bucket[target]
            edges.append((target, dist, time_ds, sid, flags))
            incoming[target].append((source, dist, time_ds, sid, flags))
        offsets.append(len(edges))
    rev_offsets = [0]
    rev_edges: list[tuple[int, int, int, int, int]] = []
    for bucket in incoming:
        bucket.sort()
        rev_edges.extend(bucket)
        rev_offsets.append(len(rev_edges))
    return CompiledGraph(nodes, offsets, edges, rev_offsets, rev_edges, streets, build_grid(nodes))


def pack_nodes(nodes: list[tuple[float, float]]) -> bytes:
    return b"".join(struct.pack("<ii", int(round(lat * 1e7)), int(round(lon * 1e7))) for lat, lon in nodes)


def pack_u32(values: list[int]) -> bytes:
    return struct.pack("<" + "I" * len(values), *[int(value) for value in values]) if values else b""


def pack_edges(edges: list[tuple[int, int, int, int, int]]) -> bytes:
    return b"".join(EDGE_STRUCT.pack(target, dist, time_ds, street, flags) for target, dist, time_ds, street, flags in edges)


def pack_streets(streets: list[str]) -> bytes:
    encoded = [name.encode("utf-8") for name in streets]
    offsets = [0]
    for raw in encoded:
        offsets.append(offsets[-1] + len(raw))
    return pack_u32([len(streets), *offsets]) + b"".join(encoded)


def build_grid(nodes: list[tuple[float, float]]) -> bytes:
    lats = [lat for lat, _lon in nodes]
    lons = [lon for _lat, lon in nodes]
    min_lat, max_lat = min(lats), max(lats)
    min_lon, max_lon = min(lons), max(lons)
    span_lat = max(max_lat - min_lat, 1e-6)
    span_lon = max(max_lon - min_lon, 1e-6)
    rows = min(128, max(1, math.ceil(span_lat / 0.005)))
    cols = min(128, max(1, math.ceil(span_lon / 0.005)))
    cell_lat = span_lat / rows
    cell_lon = span_lon / cols
    buckets: list[list[int]] = [[] for _ in range(rows * cols)]
    for index, (lat, lon) in enumerate(nodes):
        row = min(rows - 1, max(0, int((lat - min_lat) / cell_lat)))
        col = min(cols - 1, max(0, int((lon - min_lon) / cell_lon)))
        buckets[row * cols + col].append(index)
    offsets = [0]
    flat: list[int] = []
    for bucket in buckets:
        flat.extend(bucket)
        offsets.append(len(flat))
    header = struct.pack(
        "<iiIIIII",
        int(round(min_lat * 1e7)),
        int(round(min_lon * 1e7)),
        int(round(cell_lat * 1e7)),
        int(round(cell_lon * 1e7)),
        cols,
        rows,
        0,
    )
    return header + pack_u32(offsets) + pack_u32(flat)


def unpack_nodes(blob: bytes) -> list[tuple[int, int]]:
    count = len(blob) // 8
    values = struct.unpack("<" + "ii" * count, blob[: count * 8])
    return [(values[index], values[index + 1]) for index in range(0, len(values), 2)]


def unpack_u32(blob: bytes) -> list[int]:
    count = len(blob) // 4
    return list(struct.unpack("<" + "I" * count, blob[: count * 4])) if count else []


def unpack_edges(blob: bytes) -> list[tuple[int, int, int, int, int]]:
    count = len(blob) // EDGE_STRUCT.size
    return [EDGE_STRUCT.unpack_from(blob, index * EDGE_STRUCT.size) for index in range(count)]


def unpack_streets(blob: bytes) -> list[str]:
    if len(blob) < 4:
        return []
    count = struct.unpack_from("<I", blob, 0)[0]
    offsets = list(struct.unpack_from("<" + "I" * (count + 1), blob, 4))
    base = 4 + 4 * (count + 1)
    names = []
    for index in range(count):
        start = base + offsets[index]
        end = base + offsets[index + 1]
        names.append(blob[start:end].decode("utf-8"))
    return names


async def fetch_highways(app, south: float, west: float, north: float, east: float) -> list[dict]:
    query = highway_query(south, west, north, east).encode("utf-8")
    last_error: Exception | None = None
    for attempt in range(2):
        try:
            response = await app.state.client.post(
                app.state.settings.overpass_url,
                content=query,
                headers={"Content-Type": "text/plain; charset=utf-8"},
            )
            if response.status_code >= 400:
                raise UpstreamError(f"upstream status {response.status_code}")
            payload = response.json()
            elements = payload.get("elements") if isinstance(payload, dict) else None
            return elements or []
        except (UpstreamError, Exception) as exc:
            last_error = exc
            if attempt == 0:
                await asyncio.sleep(0.3)
    if last_error:
        raise UpstreamError(str(last_error))
    return []


def store_graph(conn, graph: CompiledGraph, node_count: int, edge_count: int) -> None:
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS routing_graph (
            name TEXT PRIMARY KEY,
            data BLOB NOT NULL
        )
        """
    )
    for name, data in graph.blobs().items():
        conn.execute("INSERT OR REPLACE INTO routing_graph(name, data) VALUES (?, ?)", (name, data))
    conn.execute("INSERT OR REPLACE INTO metadata(name, value) VALUES ('has_routing_graph', '1')")
    conn.execute("INSERT OR REPLACE INTO metadata(name, value) VALUES ('routing_nodes', ?)", (str(node_count),))
    conn.execute("INSERT OR REPLACE INTO metadata(name, value) VALUES ('routing_edges', ?)", (str(edge_count),))


def mark_graph_absent(conn) -> None:
    conn.execute("INSERT OR REPLACE INTO metadata(name, value) VALUES ('has_routing_graph', '0')")
