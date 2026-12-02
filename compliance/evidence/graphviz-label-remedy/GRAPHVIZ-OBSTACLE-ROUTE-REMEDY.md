# Graphviz obstacle routing source remedy

The offline Graphviz renderer will still route an edge around obstacles in
Preview, export and Quick Look. Graphviz 16.0.0 and the Viz.js build path
stay in place. The patch changes only how the obstacle visibility graph
chooses the shortest route.

## Evidence and design

Baseline main is 19afb4ba0f3aa845a17730386de6a80d367765b2. The preceding
[active compiler capture](https://github.com/Joncallim/mostlytext/actions/runs/46802835766)
links `libpathplan.a(shortestpth.o)` from `cvt.o` through `makePath`.
The source is `lib/pathplan/shortestpth.c` in the active Graphviz archive.
Its own comment cites Robert Sedgewick, *Algorithms*, 2nd ed., p. 466.
The first-edition listing (1983, chapter 31, p. 416) uses negative
tentative distances, a sign flip to mark visited nodes and a pre-array
sentinel just past the unseen value. Graphviz retains these choices
together, including the integer-bound unseen value despite double edge
lengths. The second-edition page is Graphviz’s own citation. The
first-edition comparison independently confirms the implementation pattern.
The available grants do not establish permission for the textbook adaptation.
Historical receipts preserve the older artifact and its source separately.

The replacement uses the shortest-path relaxation in
[Edsger Dijkstra's 1959 paper](https://ir.cwi.nl/pub/9256). Tentative
distance and settled state are separate. The next vertex is chosen from
finite unsettled distances and its visible neighbors are then relaxed.
Zero remains the absent-edge marker. Positive finite edge lengths are
expected from the visibility builder. Selection goes in index order
for equal weights. Parent updates require a strict improvement, so
equal-cost inputs keep the existing route choice where the old result
is valid. Storage is linear in the vertex count and work remains
quadratic for this dense matrix. The result flows through the existing
`makePath` and `Pobspath` interfaces. When no finite route exists, the
parent chain falls back to the same two endpoints used by direct
visibility. This contains an invalid route without sending missing
indices to the caller. The fallback does not guarantee obstacle avoidance.

## Verification

The pinned predecessor returned no destination parent for a connected
two-hop route whose finite cost exceeded `INT_MAX`. The replacement
returns both hops. The first random sample mostly exercised direct edges.
The revised oracle removes the direct endpoint edge in all 2,048 graphs.
It checks route equality to the predecessor and shortest distance to an
independent all-pairs solver for each selected pair. A quarter of the
graphs require traversing the entire backbone. Separate controls cover
equal costs, direct visibility, disconnected input and arithmetic overflow.

The [pinned Linux renderer build](https://github.com/Joncallim/mostlytext/actions/runs/46919894583)
passed AddressSanitizer and UndefinedBehaviorSanitizer, produced all five
wrapper outputs and matched the complete SVG and JSON bytes for 36
positioned Graphviz layouts. The cases cover Neato and FDP, two
orientations, straight lines, splines and polylines, and up to two
obstacles. Five other layout engines and malformed-then-valid input were
also checked. The [independent compiler capture](https://github.com/Joncallim/mostlytext/actions/runs/46919366845)
emitted the identical backend. All 486 linked archive candidates and
compiler dependency rules stayed the same. The same 2,359 source archive
entries are present and only the routing source body changed.

The rebuilt wrapper is 92 bytes larger. A local warmed Node comparison of
30 edges and 100 positioned obstacles produced identical 42,363-byte
SVGs. The medians over 15 paired runs were 170.9 ms before and 171.4 ms
after. These times describe that renderer fixture. Installed Preview,
Export and Quick Look checks require the signed app.

The [overlay](source-overlay/patch.json) pins the original file, the
replacement fragment and the resulting source separately. The
[renderer receipt](result.json) pins all five outputs and the route
comparison. The source offer includes the patch and its controls.
