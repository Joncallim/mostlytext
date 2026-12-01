#include <assert.h>
#include <math.h>
#include <stdbool.h>
#include <stdlib.h>

#include <label/spatial.h>
#include <util/alloc.h>

typedef struct {
    Rect_t bounds;
    size_t begin, end;
    size_t left, right;
} Extent;

struct SpatialIndex {
    Leaf_t *leaves;
    Extent *extents;
    size_t count, capacity, next;
};

SpatialIndex *spatial_open(size_t count) {
    SpatialIndex *index = gv_alloc(sizeof(*index));
    *index = (SpatialIndex){.capacity = count, .leaves = gv_calloc(count, sizeof(Leaf_t))};
    return index;
}

void spatial_close(SpatialIndex *index) {
    free(index->extents);
    free(index->leaves);
    free(index);
}

void spatial_insert(SpatialIndex *index, Leaf_t leaf) {
    assert(index->count < index->capacity);
    index->leaves[index->count++] = leaf;
}

static size_t partition(SpatialIndex *index, size_t begin, size_t end) {
    size_t slot = index->next++;
    Extent *node = &index->extents[slot];
    node->begin = begin;
    node->end = end;
    if (end - begin <= 8) {
        node->bounds = index->leaves[begin].rect;
        for (size_t i = begin + 1; i < end; ++i) {
            for (size_t c = 0; c < 2; ++c) {
                node->bounds.boundary[c] = fmin(node->bounds.boundary[c], index->leaves[i].rect.boundary[c]);
                node->bounds.boundary[c + 2] = fmax(node->bounds.boundary[c + 2], index->leaves[i].rect.boundary[c + 2]);
            }
        }
        return slot;
    }
    const size_t middle = begin + (end - begin) / 2;
    node->left = partition(index, begin, middle);
    node->right = partition(index, middle, end);
    const Rect_t a = index->extents[node->left].bounds;
    const Rect_t b = index->extents[node->right].bounds;
    node->bounds = (Rect_t){{fmin(a.boundary[0], b.boundary[0]), fmin(a.boundary[1], b.boundary[1]),
                            fmax(a.boundary[2], b.boundary[2]), fmax(a.boundary[3], b.boundary[3])}};
    return slot;
}

void spatial_prepare(SpatialIndex *index) {
    if (index->count) {
        index->extents = gv_calloc(index->count, 2 * sizeof(Extent));
        partition(index, 0, index->count);
    }
}

bool spatial_overlaps(Rect_t a, Rect_t b) {
    return a.boundary[0] <= b.boundary[2] && a.boundary[2] >= b.boundary[0] &&
           a.boundary[1] <= b.boundary[3] && a.boundary[3] >= b.boundary[1];
}

static void collect(const SpatialIndex *index, size_t slot, Rect_t query, LeafList_t **result) {
    const Extent *node = &index->extents[slot];
    if (!spatial_overlaps(node->bounds, query)) {
        return;
    }
    if (node->left) {
        collect(index, node->left, query, result);
        collect(index, node->right, query, result);
        return;
    }
    for (size_t i = node->begin; i < node->end; ++i) {
        const Leaf_t *leaf = &index->leaves[i];
        if (spatial_overlaps(leaf->rect, query)) {
            LeafList_t *match = gv_alloc(sizeof(*match));
            *match = (LeafList_t){.next = *result, .leaf = leaf};
            *result = match;
        }
    }
}

LeafList_t *spatial_search(const SpatialIndex *index, Rect_t query) {
    LeafList_t *matches = NULL;
    if (index->count) {
        collect(index, 0, query, &matches);
    }
    return matches;
}

void spatial_free_matches(LeafList_t *matches) {
    while (matches) {
        LeafList_t *next = matches->next;
        free(matches);
        matches = next;
    }
}
