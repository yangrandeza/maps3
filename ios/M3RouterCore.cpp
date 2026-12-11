// Maps3 offline router core. Author: yangrandeza. MIT License.

#include "M3RouterCore.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <queue>
#include <tuple>
#include <unordered_map>
#include <utility>
#include <vector>

namespace {

uint32_t read_u32(const uint8_t *data) {
    uint32_t value = 0;
    std::memcpy(&value, data, 4);
    return value;
}

uint16_t read_u16(const uint8_t *data) {
    uint16_t value = 0;
    std::memcpy(&value, data, 2);
    return value;
}

int32_t read_i32(const uint8_t *data) {
    int32_t value = 0;
    std::memcpy(&value, data, 4);
    return value;
}

double haversine_m(double lat1, double lon1, double lat2, double lon2) {
    const double p1 = lat1 * M_PI / 180.0;
    const double p2 = lat2 * M_PI / 180.0;
    const double dp = (lat2 - lat1) * M_PI / 180.0;
    const double dl = (lon2 - lon1) * M_PI / 180.0;
    const double a = std::sin(dp / 2) * std::sin(dp / 2) + std::cos(p1) * std::cos(p2) * std::sin(dl / 2) * std::sin(dl / 2);
    return 2.0 * 6371000.0 * std::asin(std::min(1.0, std::sqrt(a)));
}

double node_lat(const M3Graph &graph, uint32_t node) { return graph.lat_e7[node] / 1e7; }
double node_lon(const M3Graph &graph, uint32_t node) { return graph.lon_e7[node] / 1e7; }

uint32_t heuristic_ds(const M3Graph &graph, uint32_t from, uint32_t to) {
    const double meters = haversine_m(node_lat(graph, from), node_lon(graph, from), node_lat(graph, to), node_lon(graph, to));
    return (uint32_t)(meters / 36.0 * 10.0);
}

std::vector<M3Edge> read_edges(const uint8_t *data, size_t length) {
    std::vector<M3Edge> edges;
    const size_t count = length / 11;
    edges.reserve(count);
    for (size_t index = 0; index < count; ++index) {
        const uint8_t *cursor = data + index * 11;
        M3Edge edge;
        edge.target = read_u32(cursor);
        edge.dist_m = read_u16(cursor + 4);
        edge.time_ds = read_u16(cursor + 6);
        edge.street_id = read_u16(cursor + 8);
        edge.flags = cursor[10];
        edges.push_back(edge);
    }
    return edges;
}

std::vector<uint32_t> read_u32s(const uint8_t *data, size_t length) {
    std::vector<uint32_t> values(length / 4);
    for (size_t index = 0; index < values.size(); ++index) values[index] = read_u32(data + index * 4);
    return values;
}

struct SearchState {
    uint32_t g;
    uint32_t parent;
    bool closed;
    SearchState() : g(0xffffffffu), parent(0xffffffffu), closed(false) {}
};

bool bidirectional_astar(const M3Graph &graph, uint32_t start, uint32_t goal, std::vector<uint32_t> &path) {
    if (start == goal) {
        path.assign(1, start);
        return true;
    }
    std::unordered_map<uint32_t, SearchState> forward;
    std::unordered_map<uint32_t, SearchState> backward;
    typedef std::tuple<uint32_t, uint32_t, uint32_t> Item;
    std::priority_queue<Item, std::vector<Item>, std::greater<Item> > open_forward;
    std::priority_queue<Item, std::vector<Item>, std::greater<Item> > open_backward;
    forward[start].g = 0;
    backward[goal].g = 0;
    open_forward.push(Item(heuristic_ds(graph, start, goal), 0, start));
    open_backward.push(Item(heuristic_ds(graph, goal, start), 0, goal));
    uint32_t best = 0xffffffffu;
    uint32_t meet = 0xffffffffu;
    const uint32_t guard_limit = graph.node_count() * 8u + 64u;

    for (uint32_t guard = 0; guard < guard_limit && !open_forward.empty() && !open_backward.empty(); ++guard) {
        const uint32_t forward_f = std::get<0>(open_forward.top());
        const uint32_t backward_f = std::get<0>(open_backward.top());
        if (best != 0xffffffffu && (uint64_t)forward_f + backward_f >= best) break;
        const bool go_forward = forward_f <= backward_f;
        std::priority_queue<Item, std::vector<Item>, std::greater<Item> > &open = go_forward ? open_forward : open_backward;
        std::unordered_map<uint32_t, SearchState> &mine = go_forward ? forward : backward;
        std::unordered_map<uint32_t, SearchState> &other = go_forward ? backward : forward;
        const std::vector<uint32_t> &offsets = go_forward ? graph.offsets : graph.rev_offsets;
        const std::vector<M3Edge> &edges = go_forward ? graph.edges : graph.rev_edges;
        const uint32_t target = go_forward ? goal : start;
        Item item = open.top();
        open.pop();
        const uint32_t gscore = std::get<1>(item);
        const uint32_t node = std::get<2>(item);
        std::unordered_map<uint32_t, SearchState>::iterator state = mine.find(node);
        if (state == mine.end() || state->second.g != gscore || state->second.closed) continue;
        state->second.closed = true;
        std::unordered_map<uint32_t, SearchState>::iterator across = other.find(node);
        if (across != other.end() && across->second.g != 0xffffffffu) {
            const uint64_t sum = (uint64_t)state->second.g + across->second.g;
            if (sum < best) {
                best = (uint32_t)sum;
                meet = node;
            }
        }
        if (node + 1 >= offsets.size()) continue;
        for (uint32_t edge_index = offsets[node]; edge_index < offsets[node + 1] && edge_index < edges.size(); ++edge_index) {
            const M3Edge &edge = edges[edge_index];
            const uint64_t next_g64 = (uint64_t)gscore + edge.time_ds;
            if (next_g64 >= 0xffffffffull) continue;
            const uint32_t next_g = (uint32_t)next_g64;
            SearchState &next = mine[edge.target];
            if (next_g < next.g) {
                next.g = next_g;
                next.parent = node;
                next.closed = false;
                open.push(Item(next_g + heuristic_ds(graph, edge.target, target), next_g, edge.target));
                std::unordered_map<uint32_t, SearchState>::iterator other_state = other.find(edge.target);
                if (other_state != other.end() && other_state->second.g != 0xffffffffu) {
                    const uint64_t sum = (uint64_t)next_g + other_state->second.g;
                    if (sum < best) {
                        best = (uint32_t)sum;
                        meet = edge.target;
                    }
                }
            }
        }
    }
    if (meet == 0xffffffffu) return false;
    std::vector<uint32_t> left;
    for (uint32_t node = meet; node != 0xffffffffu; node = forward[node].parent) left.push_back(node);
    std::reverse(left.begin(), left.end());
    path.swap(left);
    for (uint32_t node = backward[meet].parent; node != 0xffffffffu; node = backward[node].parent) path.push_back(node);
    return !path.empty();
}

uint32_t snap_node(const M3Graph &graph, double lat, double lon) {
    if (graph.node_count() == 0 || graph.cols == 0 || graph.rows == 0 || graph.cell_lat_e7 <= 0 || graph.cell_lon_e7 <= 0) return 0xffffffffu;
    const int32_t lat_e7 = (int32_t)std::llround(lat * 1e7);
    const int32_t lon_e7 = (int32_t)std::llround(lon * 1e7);
    int row = (lat_e7 - graph.origin_lat_e7) / graph.cell_lat_e7;
    int col = (lon_e7 - graph.origin_lon_e7) / graph.cell_lon_e7;
    uint32_t best = 0xffffffffu;
    double best_distance = 1e12;
    for (int radius = 0; radius <= 3; ++radius) {
        for (int drow = -radius; drow <= radius; ++drow) {
            for (int dcol = -radius; dcol <= radius; ++dcol) {
                if (radius > 0 && std::abs(drow) != radius && std::abs(dcol) != radius) continue;
                const int cell_row = row + drow;
                const int cell_col = col + dcol;
                if (cell_row < 0 || cell_col < 0 || (uint32_t)cell_row >= graph.rows || (uint32_t)cell_col >= graph.cols) continue;
                const uint32_t cell = (uint32_t)cell_row * graph.cols + (uint32_t)cell_col;
                if (cell + 1 >= graph.cell_offsets.size()) continue;
                for (uint32_t cursor = graph.cell_offsets[cell]; cursor < graph.cell_offsets[cell + 1] && cursor < graph.cell_nodes.size(); ++cursor) {
                    const uint32_t node = graph.cell_nodes[cursor];
                    const double distance = haversine_m(lat, lon, node_lat(graph, node), node_lon(graph, node));
                    if (distance < best_distance) {
                        best_distance = distance;
                        best = node;
                    }
                }
            }
        }
        if (best != 0xffffffffu && best_distance <= 250.0) break;
    }
    if (best_distance > 800.0) return 0xffffffffu;
    return best;
}

double bearing(double lat1, double lon1, double lat2, double lon2) {
    const double y = std::sin((lon2 - lon1) * M_PI / 180.0) * std::cos(lat2 * M_PI / 180.0);
    const double x = std::cos(lat1 * M_PI / 180.0) * std::sin(lat2 * M_PI / 180.0) - std::sin(lat1 * M_PI / 180.0) * std::cos(lat2 * M_PI / 180.0) * std::cos((lon2 - lon1) * M_PI / 180.0);
    double degrees = std::atan2(y, x) * 180.0 / M_PI;
    if (degrees < 0) degrees += 360.0;
    return degrees;
}

const M3Edge *find_edge(const M3Graph &graph, uint32_t from, uint32_t to) {
    if (from + 1 >= graph.offsets.size()) return 0;
    for (uint32_t index = graph.offsets[from]; index < graph.offsets[from + 1] && index < graph.edges.size(); ++index) {
        if (graph.edges[index].target == to) return &graph.edges[index];
    }
    return 0;
}

std::string modifier_for(double delta) {
    const double absolute = std::fabs(delta);
    if (absolute < 25.0) return "straight";
    if (absolute > 160.0) return "uturn";
    const bool left = delta < 0;
    if (absolute < 60.0) return left ? "slight left" : "slight right";
    if (absolute < 120.0) return left ? "left" : "right";
    return left ? "sharp left" : "sharp right";
}

}  // namespace

bool m3_load_graph(
    const uint8_t *nodes, size_t nodes_len,
    const uint8_t *offsets, size_t offsets_len,
    const uint8_t *edges, size_t edges_len,
    const uint8_t *rev_offsets, size_t rev_offsets_len,
    const uint8_t *rev_edges, size_t rev_edges_len,
    const uint8_t *streets, size_t streets_len,
    const uint8_t *grid, size_t grid_len,
    M3Graph &graph) {
    if (!nodes || nodes_len < 8 || nodes_len % 8 != 0) return false;
    graph = M3Graph();
    const size_t node_count = nodes_len / 8;
    graph.lat_e7.resize(node_count);
    graph.lon_e7.resize(node_count);
    for (size_t index = 0; index < node_count; ++index) {
        graph.lat_e7[index] = read_i32(nodes + index * 8);
        graph.lon_e7[index] = read_i32(nodes + index * 8 + 4);
    }
    graph.offsets = read_u32s(offsets, offsets_len);
    graph.edges = read_edges(edges, edges_len);
    graph.rev_offsets = read_u32s(rev_offsets, rev_offsets_len);
    graph.rev_edges = read_edges(rev_edges, rev_edges_len);
    if (graph.offsets.size() != node_count + 1 || graph.rev_offsets.size() != node_count + 1) return false;
    if (streets && streets_len >= 8) {
        const uint32_t count = read_u32(streets);
        if (streets_len >= 4u + 4u * (count + 1u)) {
            std::vector<uint32_t> street_offsets(count + 1);
            for (uint32_t index = 0; index <= count; ++index) street_offsets[index] = read_u32(streets + 4 + index * 4);
            const size_t base = 4 + 4 * (count + 1);
            graph.streets.resize(count);
            for (uint32_t index = 0; index < count; ++index) {
                const size_t start = base + street_offsets[index];
                const size_t end = base + street_offsets[index + 1];
                if (end < start || end > streets_len) return false;
                graph.streets[index].assign(reinterpret_cast<const char *>(streets + start), end - start);
            }
        }
    }
    if (!grid || grid_len < 28) return false;
    graph.origin_lat_e7 = read_i32(grid);
    graph.origin_lon_e7 = read_i32(grid + 4);
    graph.cell_lat_e7 = read_i32(grid + 8);
    graph.cell_lon_e7 = read_i32(grid + 12);
    graph.cols = read_u32(grid + 16);
    graph.rows = read_u32(grid + 20);
    const uint32_t cells = graph.cols * graph.rows;
    const size_t offset_bytes = (size_t)(cells + 1) * 4;
    if (grid_len < 28 + offset_bytes) return false;
    graph.cell_offsets = read_u32s(grid + 28, offset_bytes);
    const size_t node_bytes = grid_len - 28 - offset_bytes;
    graph.cell_nodes = read_u32s(grid + 28 + offset_bytes, node_bytes);
    return true;
}

bool m3_route_nodes(const M3Graph &graph, uint32_t start, uint32_t goal, std::vector<uint32_t> &path) {
    return bidirectional_astar(graph, start, goal, path);
}

bool m3_route(const M3Graph &graph, double from_lat, double from_lon, double to_lat, double to_lon, M3RawRoute &route) {
    route = M3RawRoute();
    const uint32_t start = snap_node(graph, from_lat, from_lon);
    const uint32_t goal = snap_node(graph, to_lat, to_lon);
    if (start == 0xffffffffu || goal == 0xffffffffu) return false;
    std::vector<uint32_t> path;
    if (!bidirectional_astar(graph, start, goal, path)) return false;
    double distance = 0;
    double deciseconds = 0;
    std::vector<const M3Edge *> hops;
    for (size_t index = 1; index < path.size(); ++index) {
        const M3Edge *edge = find_edge(graph, path[index - 1], path[index]);
        if (!edge) return false;
        hops.push_back(edge);
        distance += edge->dist_m;
        deciseconds += edge->time_ds;
    }
    route.ok = true;
    route.distance_m = distance;
    route.duration_s = deciseconds / 10.0;
    for (size_t index = 0; index < path.size(); ++index) {
        route.geometry.push_back(std::make_pair(node_lat(graph, path[index]), node_lon(graph, path[index])));
    }
    if (path.size() == 1) {
        M3RawStep step;
        step.maneuver = "arrive";
        step.modifier = "";
        step.lat = node_lat(graph, path[0]);
        step.lon = node_lon(graph, path[0]);
        route.steps.push_back(step);
        return true;
    }
    M3RawStep depart;
    depart.maneuver = "depart";
    depart.modifier = "straight";
    depart.name = hops[0]->street_id < graph.streets.size() ? graph.streets[hops[0]->street_id] : "";
    depart.distance_m = hops[0]->dist_m;
    depart.duration_s = hops[0]->time_ds / 10.0;
    depart.lat = node_lat(graph, path[0]);
    depart.lon = node_lon(graph, path[0]);
    route.steps.push_back(depart);
    double step_distance = hops[0]->dist_m;
    double step_time = hops[0]->time_ds / 10.0;
    uint16_t step_street = hops[0]->street_id;
    for (size_t index = 1; index < hops.size(); ++index) {
        const double incoming = bearing(node_lat(graph, path[index - 1]), node_lon(graph, path[index - 1]), node_lat(graph, path[index]), node_lon(graph, path[index]));
        const double outgoing = bearing(node_lat(graph, path[index]), node_lon(graph, path[index]), node_lat(graph, path[index + 1]), node_lon(graph, path[index + 1]));
        double delta = outgoing - incoming;
        while (delta > 180.0) delta -= 360.0;
        while (delta < -180.0) delta += 360.0;
        const bool same_street = hops[index]->street_id == step_street;
        if (same_street && std::fabs(delta) < 25.0) {
            step_distance += hops[index]->dist_m;
            step_time += hops[index]->time_ds / 10.0;
            route.steps.back().distance_m = step_distance;
            route.steps.back().duration_s = step_time;
            continue;
        }
        M3RawStep step;
        step.maneuver = std::fabs(delta) < 25.0 ? "continue" : "turn";
        step.modifier = modifier_for(delta);
        step.name = hops[index]->street_id < graph.streets.size() ? graph.streets[hops[index]->street_id] : "";
        step.distance_m = hops[index]->dist_m;
        step.duration_s = hops[index]->time_ds / 10.0;
        step.lat = node_lat(graph, path[index]);
        step.lon = node_lon(graph, path[index]);
        route.steps.push_back(step);
        step_distance = step.distance_m;
        step_time = step.duration_s;
        step_street = hops[index]->street_id;
    }
    M3RawStep arrive;
    arrive.maneuver = "arrive";
    arrive.modifier = "";
    arrive.lat = node_lat(graph, path.back());
    arrive.lon = node_lon(graph, path.back());
    route.steps.push_back(arrive);
    return true;
}
