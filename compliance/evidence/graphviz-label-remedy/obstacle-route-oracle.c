#include <assert.h>
#include <float.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <pathplan/vis.h>

enum { MAX_VERTICES = 16, SAMPLES = 2048 };
static bool direct_visibility;

bool directVis(Ppoint_t p, int pp, Ppoint_t q, int qp, vconfig_t *config) {
    (void)p;
    (void)pp;
    (void)q;
    (void)qp;
    (void)config;
    return direct_visibility;
}

int *predecessorMakePath(Ppoint_t p, int pp, COORD *pvis,
                         Ppoint_t q, int qp, COORD *qvis, vconfig_t *conf);

static uint32_t random_state = UINT32_C(0x47445631);

static uint32_t next_random(void) {
    random_state ^= random_state << 13;
    random_state ^= random_state >> 17;
    random_state ^= random_state << 5;
    return random_state;
}

static vconfig_t configuration(int count, COORD cost[MAX_VERTICES][MAX_VERTICES],
                              COORD *rows[MAX_VERTICES]) {
    for (int index = 0; index < count; ++index)
        rows[index] = cost[index];
    return (vconfig_t){.N = count - 2, .vis = rows};
}

static int *route(vconfig_t *config, COORD cost[MAX_VERTICES][MAX_VERTICES], bool old) {
    const Ppoint_t start = {0.0, 0.0};
    const Ppoint_t finish = {0.0, 1.0};
    COORD *from = cost[config->N + 1];
    COORD *to = cost[config->N];
    if (old)
        return predecessorMakePath(start, 0, from, finish, 0, to, config);
    return makePath(start, 0, from, finish, 0, to, config);
}

static void verify_expected_cases(void) {
    COORD cost[MAX_VERTICES][MAX_VERTICES] = {{0}};
    COORD *rows[MAX_VERTICES] = {NULL};
    vconfig_t config = configuration(3, cost, rows);
    cost[2][0] = (COORD)INT_MAX - 1.0;
    cost[1][0] = 3.0;
    int *current = route(&config, cost, false);
    int *old = route(&config, cost, true);
    assert(old[1] == -1 && old[0] == 2);
    assert(current[1] == 0 && current[0] == 2 && current[2] == -1);
    free(old);
    free(current);

    cost[2][0] = 0.0;
    current = route(&config, cost, false);
    assert(current[1] == 2 && current[0] == -1 && current[2] == -1);
    free(current);

    cost[2][0] = DBL_MAX;
    cost[1][0] = DBL_MAX;
    current = route(&config, cost, false);
    assert(current[1] == 2 && current[0] == 2 && current[2] == -1);
    free(current);

    config = configuration(4, cost, rows);
    cost[2][0] = cost[2][1] = cost[3][0] = cost[3][1] = 1.0;
    cost[3][2] = 0.0;
    current = route(&config, cost, false);
    assert(current[2] == 0 && current[0] == 3);
    free(current);
    direct_visibility = true;
    current = route(&config, cost, false);
    assert(current[2] == 3);
    free(current);
    direct_visibility = false;
}

static void verify_graph(int count, bool chain_only) {
    COORD cost[MAX_VERTICES][MAX_VERTICES] = {{0}};
    COORD distances[MAX_VERTICES][MAX_VERTICES] = {{0}};
    COORD *rows[MAX_VERTICES] = {NULL};
    vconfig_t config = configuration(count, cost, rows);
    const int source = count - 1, destination = count - 2;
    for (int vertex = 0; vertex < count; ++vertex) {
        for (int neighbor = 0; neighbor < vertex; ++neighbor) {
            const uint32_t weight = next_random() % 12;
            const bool chain_edge = vertex == source
                                        ? neighbor == 0
                                        : neighbor == vertex - 1;
            if (chain_edge) {
                cost[vertex][neighbor] = 1.0 + weight / 4.0;
            } else if (!chain_only && weight >= 5 &&
                       !(vertex == source && neighbor == destination)) {
                cost[vertex][neighbor] = weight / 4.0;
            }
            const COORD length = cost[vertex][neighbor];
            distances[vertex][neighbor] = distances[neighbor][vertex] =
                length == 0 ? INFINITY : length;
        }
    }
    for (int transfer = 0; transfer < count; ++transfer) {
        for (int origin = 0; origin < count; ++origin) {
            for (int end = 0; end < count; ++end) {
                const COORD through_transfer = distances[origin][transfer] + distances[transfer][end];
                if (through_transfer < distances[origin][end])
                    distances[origin][end] = through_transfer;
            }
        }
    }

    int *current = route(&config, cost, false);
    int *old = route(&config, cost, true);
    COORD length = 0.0;
    int vertex = destination;
    int hop = 0;
    for (; vertex != source; ++hop) {
        assert(hop < count - 1);
        const int parent = current[vertex];
        assert(parent >= 0 && parent < count && parent != vertex);
        assert(parent == old[vertex]);
        const COORD edge = parent < vertex ? cost[vertex][parent] : cost[parent][vertex];
        assert(edge > 0.0);
        length += edge;
        vertex = parent;
    }
    assert(hop > 1);
    if (chain_only)
        assert(hop == count - 1);
    assert(length == distances[source][destination]);
    free(old);
    free(current);
}

int main(void) {
    verify_expected_cases();
    for (int sample = 0; sample < SAMPLES; ++sample)
        verify_graph(3 + (int)(next_random() % (MAX_VERTICES - 2)), sample % 4 == 0);
    printf("PASS: %d exact multihop predecessor routes and oracle distances; finite long route, disconnected graph, overflow, tie and direct visibility\n",
           SAMPLES);
}
