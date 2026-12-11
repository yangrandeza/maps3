"""Road-graph compile and CSR round trip. Author: yangrandeza. MIT License."""

from app.routing_graph import compile_highways, unpack_edges, unpack_nodes, unpack_streets, unpack_u32

ELEMENTS = [
    {"type": "node", "id": 1, "lat": 0.0, "lon": 0.0},
    {"type": "node", "id": 2, "lat": 0.001, "lon": 0.0},
    {"type": "node", "id": 3, "lat": 0.001, "lon": 0.001},
    {
        "type": "way",
        "id": 10,
        "nodes": [1, 2],
        "tags": {"highway": "residential", "name": "Rua A", "oneway": "yes"},
    },
    {
        "type": "way",
        "id": 11,
        "nodes": [2, 3],
        "tags": {"highway": "primary", "name": "Avenida B", "maxspeed": "50"},
    },
]


def test_compile_round_trip_and_oneway():
    graph = compile_highways(ELEMENTS)
    assert graph is not None
    blobs = graph.blobs()
    nodes = unpack_nodes(blobs["nodes"])
    offsets = unpack_u32(blobs["offsets"])
    edges = unpack_edges(blobs["edges"])
    rev_offsets = unpack_u32(blobs["rev_offsets"])
    streets = unpack_streets(blobs["streets"])
    assert len(nodes) == 3
    assert offsets[0] == 0 and offsets[-1] == len(edges)
    assert len(rev_offsets) == len(offsets)
    assert "Rua A" in streets and "Avenida B" in streets
    forward = {(nodes and index, edge[0]) for index, edge in enumerate(edges)}
    # Node 1 is only connected forward to node 2 because the first way is oneway.
    targets_from_first = [edge[0] for edge in edges[offsets[0] : offsets[1]]]
    assert targets_from_first == [1]
    back_to_first = [edge[0] for edge in edges if edge[0] == 0]
    assert back_to_first == []
    assert blobs["nodes"] == graph.blobs()["nodes"]
    assert len(blobs["grid"]) > 28
