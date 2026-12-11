// Maps3 offline router core. Author: yangrandeza. MIT License.
// Little-endian CSR graph shared with backend/app/routing_graph.py.

#ifndef M3_ROUTER_CORE_HPP
#define M3_ROUTER_CORE_HPP

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

struct M3Edge {
    uint32_t target;
    uint16_t dist_m;
    uint16_t time_ds;
    uint16_t street_id;
    uint8_t flags;
};

struct M3Graph {
    std::vector<int32_t> lat_e7;
    std::vector<int32_t> lon_e7;
    std::vector<uint32_t> offsets;
    std::vector<M3Edge> edges;
    std::vector<uint32_t> rev_offsets;
    std::vector<M3Edge> rev_edges;
    std::vector<std::string> streets;
    int32_t origin_lat_e7;
    int32_t origin_lon_e7;
    int32_t cell_lat_e7;
    int32_t cell_lon_e7;
    uint32_t cols;
    uint32_t rows;
    std::vector<uint32_t> cell_offsets;
    std::vector<uint32_t> cell_nodes;

    uint32_t node_count() const { return (uint32_t)lat_e7.size(); }
};

struct M3RawStep {
    std::string maneuver;
    std::string modifier;
    std::string name;
    double distance_m;
    double duration_s;
    double lat;
    double lon;
};

struct M3RawRoute {
    bool ok;
    double distance_m;
    double duration_s;
    std::vector<std::pair<double, double> > geometry;
    std::vector<M3RawStep> steps;
};

bool m3_load_graph(
    const uint8_t *nodes, size_t nodes_len,
    const uint8_t *offsets, size_t offsets_len,
    const uint8_t *edges, size_t edges_len,
    const uint8_t *rev_offsets, size_t rev_offsets_len,
    const uint8_t *rev_edges, size_t rev_edges_len,
    const uint8_t *streets, size_t streets_len,
    const uint8_t *grid, size_t grid_len,
    M3Graph &graph);

bool m3_route(const M3Graph &graph, double from_lat, double from_lon, double to_lat, double to_lon, M3RawRoute &route);
bool m3_route_nodes(const M3Graph &graph, uint32_t start, uint32_t goal, std::vector<uint32_t> &path);

#endif
