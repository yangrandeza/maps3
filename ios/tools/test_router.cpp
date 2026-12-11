// Host test for the offline bidirectional A* core. Author: yangrandeza. MIT License.

#include "M3RouterCore.hpp"

#include <cstdio>
#include <cstdlib>

static M3Edge edge(uint32_t target, uint16_t cost) {
    M3Edge value;
    value.target = target;
    value.dist_m = cost;
    value.time_ds = cost;
    value.street_id = 0;
    value.flags = 0;
    return value;
}

int main() {
    M3Graph graph;
    graph.lat_e7 = {0, 100000, 100000, 0};
    graph.lon_e7 = {0, 0, 100000, 100000};
    graph.offsets = {0, 2, 3, 3, 4};
    graph.edges = {edge(1, 10), edge(3, 80), edge(2, 10), edge(2, 80)};
    graph.rev_offsets = {0, 0, 1, 3, 4};
    graph.rev_edges = {edge(0, 10), edge(1, 10), edge(3, 80), edge(0, 80)};
    graph.streets.push_back("");
    std::vector<uint32_t> path;
    if (!m3_route_nodes(graph, 0, 2, path)) {
        std::fprintf(stderr, "no route\n");
        return 1;
    }
    if (path.size() != 3 || path[0] != 0 || path[1] != 1 || path[2] != 2) {
        std::fprintf(stderr, "unexpected path\n");
        return 1;
    }
    std::vector<uint32_t> missing;
    if (m3_route_nodes(graph, 1, 0, missing)) {
        std::fprintf(stderr, "reverse edge should not exist\n");
        return 1;
    }
    std::printf("ok\n");
    return 0;
}
