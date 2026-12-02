#include <assert.h>
#include <math.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

typedef struct { double x, y; } pointf;
typedef struct { pointf output[2][19]; size_t counts[2]; int filled[2]; unsigned calls; } GVJ_t;
static void gvrender_beziercurve(GVJ_t *job, pointf *points, size_t count, int filled) {
    assert(job->calls < 2);
    assert(count <= 19);
    job->counts[job->calls] = count;
    job->filled[job->calls] = filled;
    memcpy(job->output[job->calls++], points, count * sizeof(pointf));
}
#define cylinder_size old_size
#define cylinder_vertices old_vertices
#define cylinder_draw old_draw
#include "legacy.inc"
#undef cylinder_draw
#undef cylinder_vertices
#undef cylinder_size
#include "cylinder.inc"
static void check(double width, double height) {
    pointf bounds = {width, height};
    pointf old[19], candidate[19];
    old_vertices(old, &bounds);
    cylinder_vertices(candidate, &bounds);
    const double tolerance = 0.000502 * fmax(width / 2, height / 11) + 1e-10;
    for (size_t i = 0; i < 19; ++i) {
        assert(fabs(old[i].x - candidate[i].x) <= tolerance);
        assert(fabs(old[i].y - candidate[i].y) <= tolerance);
    }
    assert(candidate[0].x == candidate[18].x && candidate[0].y == candidate[18].y);
    assert(fabs(candidate[3].y - height / 2) < 1e-12);
    assert(fabs(candidate[12].y + height / 2) < 1e-12);
    assert(candidate[6].x == -width / 2 && candidate[9].x == -width / 2);
    assert(old_size(bounds).y == cylinder_size(bounds).y);
    GVJ_t old_ink = {0}, new_ink = {0};
    old_draw(&old_ink, old, 19, 1);
    cylinder_draw(&new_ink, candidate, 19, 1);
    assert(new_ink.calls == 2);
    for (size_t path = 0; path < 2; ++path) {
        assert(old_ink.counts[path] == new_ink.counts[path] && old_ink.filled[path] == new_ink.filled[path]);
        for (size_t i = 0; i < old_ink.counts[path]; ++i) {
            assert(fabs(old_ink.output[path][i].x - new_ink.output[path][i].x) <= tolerance);
            assert(fabs(old_ink.output[path][i].y - new_ink.output[path][i].y) <= tolerance);
        }
    }
}

int main(void) {
    for (size_t w = 1; w <= 32; ++w)
        for (size_t h = 1; h <= 32; ++h)
            check((double)w * 7.3, (double)h * 4.7);
    puts("1,024 cylinder geometries, outlines and reflected seams passed under ASan/UBSan");
}
