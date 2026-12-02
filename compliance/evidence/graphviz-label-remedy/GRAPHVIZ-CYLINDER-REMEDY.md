# Graphviz cylinder source remedy

The Graphviz cylinder shape still draws a database symbol in offline
Preview, export and Quick Look. The change keeps Graphviz 16.0.0, Viz.js
3.30.0, the toolchain, and the layout and rendering interfaces.

## Source decision

[Graphviz's 2016 cylinder introduction](https://gitlab.com/graphviz/graphviz/-/commit/ca9d461eaf709fba9db88a49e9bc813dd38e18a2)
by Emden Gansner cites [Brandon Rhodes's 2007 PostScript example](https://rhodesmill.org/brandon/2007/a-database-symbol-for-graphviz/).
The 2007 download has SHA-256
`ac2fdd3e1f2d71fa7b9213f60395c5a22d205b408156f322c2d5eac935c0a896`.
It uses the same unusual decimal control factor and symmetric cap/rim
construction. The available file and article do not state a code grant.
The preceding active link map includes the cylinder size and vertex
functions in the shipped WebAssembly.

The replacement derives each elliptical quadrant from its endpoint tangents
and the midpoint at `(1/√2, 1/√2)` in unit-circle coordinates. Evaluating the
cubic at its midpoint gives the tangent distance `4(√2−1)/3`. The routine
scales those tangent controls into the node's bounds, joins the two caps
with straight sides and draws the visible rim. The overlay retains the
shape's existing size, clipping boundary and renderer dispatch. It replaces
one bounded source fragment and verifies the original file, the new
fragment and the resulting file by SHA-256. The source offer contains the
replacement under Graphviz's component terms.

## Verification

A sanitizer run checked 1,024 widths and heights, the closed outline,
front rim and fill dispatch. The first oracle used bit-for-bit equality
for a mathematical extent assembled by floating-point addition. That
assertion failed from rounding. The corrected oracle uses a sub-picopoint
tolerance for the exact geometric extent.

The [pinned Linux renderer build](https://github.com/Joncallim/mostlytext/actions/runs/46802346561)
reproduced all five wrapper formats from the new source archive.
The [SVG comparison](cylinder-geometry.json) covers 42 cylinder drawings
in seven engines, with three sizes and both fill modes. All 16 non-cylinder
controls rendered byte for byte. Patchwork intentionally renders rectangles
for the tested inputs. The largest coordinate difference was 0.06 pt across
the tested cases. The change in tangent factor scales with cylinder size.
Identical old inputs fail the comparison's changed-geometry control.
The existing external-label and 40 colour/entity output checks pass against
the rebuilt resource, and the exact 44 font-width arrays and 21 generated
parser/scanner tables still match the recorded sources. The first fixture
included Patchwork among the cylinder drawers and failed the expected shape
assertion. Patchwork remains in the non-cylinder controls.

This receipt records the offline renderer. The notice window, installed app,
signed candidate and corresponding-source publication have separate checks.

The source package includes the sanitizer oracle and SVG comparator. The
oracle's predecessor fixture comes from the pinned unmodified Graphviz
archive, as shown in the renderer workflow. Use the exact two built bundles
in the SVG comparator. Their SHA-256 values are in the comparison receipt.
