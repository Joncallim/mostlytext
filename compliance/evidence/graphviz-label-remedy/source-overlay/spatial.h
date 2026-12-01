#pragma once
#include <stdbool.h>
#include <stddef.h>

typedef struct {
    double boundary[4];
} Rect_t;

typedef struct {
    Rect_t rect;
    void *data;
} Leaf_t;

typedef struct LeafList {
    struct LeafList *next;
    const Leaf_t *leaf;
} LeafList_t;

typedef struct SpatialIndex SpatialIndex;

SpatialIndex *spatial_open(size_t count);
void spatial_close(SpatialIndex *index);
void spatial_insert(SpatialIndex *index, Leaf_t leaf);
void spatial_prepare(SpatialIndex *index);
LeafList_t *spatial_search(const SpatialIndex *index, Rect_t query);
bool spatial_overlaps(Rect_t a, Rect_t b);
void spatial_free_matches(LeafList_t *matches);
