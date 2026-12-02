# Active Graphviz project inputs and orthogonal routing

The compiler capture for the active renderer records 266 Graphviz and
Expat dependency rules and the direct Viz wrapper rule. The
[project input ledger](project-inputs.tsv) resolves 456 Graphviz source
paths, 25 Expat paths and `viz.c` to exact preferred source bytes. It also
maps 13 installed header names to their source files and verifies the
corresponding Automake installation declarations.
Two generated configuration headers have separate entries. The archive
includes their templates and configure recipes. The compiler capture
names these headers but provides no exact hash for the generated copies.
The [receipt](project-inputs.json) binds the graph to the source bytes.
The [hosted capture](https://github.com/Joncallim/mostlytext/actions/runs/46802835766)
ties the graph to the reproduced backend. The [installed compiler](installed-header-review.md)
and [SDK dependency](sdk-dependency-review.md) reviews cover the system paths
separately. The compile input inventory accounts for candidates before
linking and optimization.

## Orthogonal edge routing

Graphviz cites Narkhede and Manocha's *Fast Polygon Triangulation Based on
Seidel's Algorithm* in `lib/ortho/trap.h` and `lib/ortho/trapezoid.c`.
The authors' [article and linked code](https://gamma-web.iacs.umd.edu/SEIDEL/)
describe the trapezoid decomposition phase. The
[Graphics Gems V source](https://github.com/erich666/GraphicsGems/tree/aed3c42de96bb34c6ed5d517040a86c93ff9e5f1/gemsv/ch7-5)
contains the matching C implementation and the release README's statement.

The graph and the reference share the segment and trapezoid layouts,
including their neighbour and query-tree fields. The implementation
contains the same named sequence of routines for query initialization,
endpoint location, insertion and trapezoid merging. Graphviz replaces
fixed arrays with its own growable lists, passes the tree and lists through
parameters and adapts numeric and validity checks. The two files keep their
Graphviz EPL notices alongside the README's original
[public-domain dedication](../../licenses/graphviz-ortho-seidel--PUBLIC-DOMAIN.txt),
signed by Atul Narkhede.
The broader Graphics Gems root terms are retained elsewhere in the notice
bundle. The [origin receipt](ortho-origin.json) records exact code and donor
file digests and the active `libgvc.a(trapezoid.o)` linker symbols.

The [offline runtime check](verify-ortho.cjs) read three diagrams through the
pinned renderer. It checked finite, axis-aligned segments and compared
the result with the same inputs routed as polylines. Two inputs produced
turns. The first check assumed the simple diamond would turn as well.
Its four edges were already straight, so the final check measures
the turns and separately requires a different result from the polyline
control for each input. The [runtime receipt](ortho-runtime.json) records
the expected graph and output digests.

Run [verify-project-inputs.py](verify-project-inputs.py) with the three
matching files from the current `wrapper-context` in this order: the
Graphviz tar, the Expat tar and `viz.c`. The script binds these files to
the included compiler capture and compares the complete ledger and
configuration recipe receipt. The optional runtime check takes the
matching repository `viz-global.js` as input.
