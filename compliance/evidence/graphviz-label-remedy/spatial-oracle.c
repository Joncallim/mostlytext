#include <label/spatial.h>
#include <assert.h>
#include <stdint.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static uint32_t prng = 43;

static double coord(void) {
    prng = prng * UINT32_C(1664525) + UINT32_C(1013904223);
    return (double)(prng & UINT32_C(255)) / 4.0;
}

static Rect_t rect(void) {
    const double x = coord(), y = coord(), width = coord() / 3, height = coord() / 3;
    return (Rect_t){{x, y, x + width, y + height}};
}

static void check(size_t n) {
    SpatialIndex *index = spatial_open(n);
    Leaf_t *inputs = calloc(n, sizeof(Leaf_t));
    for (size_t i = 0; i < n; ++i) {
        inputs[i] = (Leaf_t){.rect = rect(), .data = &inputs[i]};
        spatial_insert(index, inputs[i]);
    }
    spatial_prepare(index);
    for (size_t q = 0; q < 1024; ++q) {
        Rect_t query = q < n ? inputs[q].rect : rect();
        LeafList_t *found = spatial_search(index, query);
        LeafList_t *expected = found;
        for (size_t i = n; i > 0; --i) {
            Leaf_t *known = &inputs[i - 1];
            const double *a = known->rect.boundary, *b = query.boundary;
            if (fmax(a[0], b[0]) <= fmin(a[2], b[2]) && fmax(a[1], b[1]) <= fmin(a[3], b[3])) {
                assert(expected && expected->leaf->data == known);
                expected = expected->next;
            }
        }
        assert(expected == NULL);
        spatial_free_matches(found);
    }
    free(inputs);
    spatial_close(index);
}

int main(void) {
    const size_t counts[] = {0,1,8,9,63,64,65,66,128,512,2048};
    for (size_t i = 0; i < sizeof(counts) / sizeof(counts[0]); ++i) {
        check(counts[i]);
    }
    puts("11264 brute-force rectangle queries matched, including the legacy split threshold");
}
