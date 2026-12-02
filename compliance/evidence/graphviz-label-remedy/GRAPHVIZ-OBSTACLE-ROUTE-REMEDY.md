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
The verified first-edition listing (1983, chapter 31, p. 416) uses negative tentative distances,
a sign flip to mark visited nodes and a pre-array sentinel just past the
unseen value. Graphviz retains these choices together, including the
integer-bound unseen value despite double edge lengths. The second-edition page is Graphviz’s own citation. The first-edition comparison confirms the implementation pattern independently. The available grants do not establish permission for the textbook adaptation. Historical receipts preserve
the older artifact and its source separately.

The replacement uses the shortest-path relaxation in
[Edsger Dijkstra's 1959 paper](https://ir.cwi.nl/pub/9256). Tentative
distance and settled state are separate. The next vertex is chosen from
finite unsettled distances and its visible neighbors are then relaxed.
Zero remains the absent-edge marker. Positive finite edge lengths are
expected from the visibility builder. Selection goes in index order
for equal weights. Parent updates require a strict improvement, so
equal-cost inputs keep the existing route choice where the old result
is valid. Storage is linear in the vertex count and work remains
quadratic for this dense matrix. Feed the result through the existing
`makePath` and `Pobspath` interfaces. When no finite route exists, the
parent chain falls back to the same two endpoints used by direct
visibility. This contains an invalid route without sending missing
indices to the caller.

## Verification and integration

Prove a finite route above the prior distance limit before changing the
source. Compare ordinary positive-weight cases to the exact original
function and an all-pairs distance oracle. Include equal costs, missing
edges, direct visibility, disconnected inputs and repeated calls. Compare
complete offline SVGs from the preceding and rebuilt wrappers for positioned
node obstacles, direct edges and control layouts. Use the existing pinned
Linux rebuild, compiler capture, source archive and compliance recipes.
The source/package/renderer hashes and shipped resources are frozen only
after the rebuild, runtime comparison and review. Signed native checks and
public source authorization stay separate.
