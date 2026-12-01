# Graphviz external-label source remedy

## User outcome

Graphviz keeps offline rendering and its existing file formats. Busy diagrams
with external labels receive complete overlap searches after the old 64-branch
boundary. Preview, export and Quick Look share the same renderer bundle.

## Scope

The current baseline uses Graphviz 16.0.0 in Viz.js 3.30.0. Its external-label
index derives from an exact 1985 archive with no independently preserved
original grant. The original Graphviz header records the maintainer's account.
The replacement uses the labeler's existing immutable rectangles and a
binary hierarchy over its existing Hilbert ordering. The historical R-tree
code is removed. The Hilbert arithmetic has an explicit code grant.
Its new comments are independently worded.

The boundaries stay within the Graphviz lib/label implementation. Existing
graph layout engines, output wrapper, Emscripten flags, compiler and font
tables stay pinned. The index is built once per label placement and frees
its arrays and temporary match lists. The replacement uses minimum lower
corners and maximum upper corners.

## Acceptance

Native external labels with 63 and 64 objects match baseline. At 65 objects
the legacy upper-bound bug drops genuine overlaps. The replacement keeps all
65 labels and the estimated overlap count falls from 54 to 31. At 66 and 128
objects it falls from 55 to 32 and 109 to 70. The 11,264 native rectangle
queries match a brute-force oracle under AddressSanitizer and UndefinedBehavior
Sanitizer. A comment-only compile from a stable filename produces an identical
native object.

The actual shipped WASM still requires validation. Prepare the verified pinned
Viz.js wrapper context and substitute the verified Graphviz source tarball.
Retain all five rebuilt output hashes and the renderer results. Run offline
ordinary and tapered fixtures, five external-label cases, bad-input retry,
retained notices and app Preview/Export regressions in the current lanes.

Two initial prototypes changed placement in 34 of 72 fixtures. A trace found
that the old index reports zero hits on the 65-object test after its first
split. The replacement restores the overlap contract. A 2,048-object dense
native fixture increased from 7.59 to 42.58 ms median process wall time over
six calls. The sparse fixture was 7.66 ms before and 7.39 ms after. Measure
the exact WebAssembly renderer separately.
