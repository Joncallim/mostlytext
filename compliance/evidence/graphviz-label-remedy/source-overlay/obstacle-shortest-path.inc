/* Select the least-distance unsettled vertex, then extend paths through it.
 * See E. W. Dijkstra, Numerische Mathematik 1 (1959), pp. 269–271.
 */
static int *shortestPath(int source, int destination, int vertex_count,
                         array2 adjacency) {
    int *parent = gv_calloc(vertex_count, sizeof(*parent));
    COORD *distance = gv_calloc(vertex_count, sizeof(*distance));
    bool *settled = gv_calloc(vertex_count, sizeof(*settled));
    for (int vertex = 0; vertex < vertex_count; ++vertex) {
        parent[vertex] = -1;
        distance[vertex] = INFINITY;
    }
    distance[source] = 0;

    for (;;) {
        int nearest = -1;
        COORD nearest_distance = INFINITY;
        // Visiting in index order makes equal-cost routes deterministic.
        for (int vertex = 0; vertex < vertex_count; ++vertex) {
            if (!settled[vertex] && distance[vertex] < nearest_distance) {
                nearest = vertex;
                nearest_distance = distance[vertex];
            }
        }
        if (nearest < 0 || nearest == destination)
            break;

        settled[nearest] = true;
        for (int neighbor = 0; neighbor < vertex_count; ++neighbor) {
            if (settled[neighbor] || neighbor == nearest)
                continue;
            const COORD length = neighbor < nearest
                                    ? adjacency[nearest][neighbor]
                                    : adjacency[neighbor][nearest];
            // Each visibility row stores only edges to lower indices.
            const COORD via_nearest = nearest_distance + length;
            if (length > 0 && via_nearest < distance[neighbor]) {
                distance[neighbor] = via_nearest;
                parent[neighbor] = nearest;
            }
        }
    }

    free(settled);
    free(distance);
    if (parent[destination] == -1) {
        // The route consumer needs a chain back to the source. Use the two
        // endpoints when the visibility graph cannot supply a finite route.
        parent[destination] = source;
    }
    return parent;
}
