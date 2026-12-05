# Renderer source review for revision 8

The baseline is `633688142d6ff5bfa396b7dae9cf2ec1651abea4`.
Revision 8 proposes a new D2 source-only offer. The verified revision 7
Graphviz and Mermaid TeX offers already match the corresponding code and
data in this candidate. Their archive bytes and original URLs carry forward.
Publication of the D2 package requires owner approval and anonymous
download verification before the inventory can describe that offer as verified.

## D2

The preferred source changes the embedded Dagre JavaScript and its Brotli
companion, using the [reviewed queue replacement](../d2-script-correspondence/dagre-retained.md)
and removing the unused Graphlib shortest-path and minimum-spanning-tree
implementations. The source package includes editable Dagre and Graphlib
sources, original MIT notices, the Go source and modules, ELK, the JavaScript
Brotli decoder, fonts, local changes and build instructions. The matching
component notices agree with the offer in the inventory and carry the
original terms alongside MostlyText's MIT terms.

The [successor receipt](../d2-script-correspondence/dagre-successor.json)
identifies the exact shipped resources on this branch. An offline rebuild
from the proposed source returns the exact browser WebAssembly, universal
static library and C bridge header. The independent readback checked that
the edit script regenerates the two Dagre files from the previous source.
It also identified nine unused pprof test binaries; the new preferred
source projection omits them. The source archive retains the Go-owned
test data whose generators and inputs it contains. The 16 restored Go ZIPs
and their go.mod files match the preceding build byte for byte.

The offline comparison matched 240 standalone Dagre layouts, 31 browser
Dagre and 31 browser ELK cases, and 30 bridge SVGs on each native
architecture plus the empty-input refusal. The initial bridge comparison
stopped at the predecessor's empty-input refusal before the corrected
comparison treated it as an explicit control. Eighteen headless WebKit
resource-policy and D2 renderer tests passed on the candidate.

Current browser error-table attribution also binds the successor. The
[separate receipt](../d2-script-correspondence/dagre-successor-errno.json)
records the same function position, length and table slot, and a sole
translated address whose eight data bytes match. Its Wasm digest differs
because the shorter Dagre payload changes data offsets. The original
Go provenance and rendering records retain their predecessor hashes.
The revised offer and final installed font, worker and notice checks remain
open, along with the wider retained per-file provenance conclusion.

## Graphviz

The current link capture matches 484 source routes: 196 Graphviz, four
Expat and 284 SDK. The project compile ledger binds 480 source inputs
and 13 installed aliases. The SDK notice check binds the 284 selected
routes to their source families and original terms, and the SDK compile
ledger covers 1,326 inputs. The [current review index](../graphviz-link-inputs/README.md)
links the Emscripten glue, generated parsers, character-width data, file
origins and Graphviz source overlays. The exact five-output rebuild used
these project inputs. The notice correction updates the hash and revision 7
source link in the app resource. It leaves the renderer bytes alone.

The project and header review rechecked the external references found in the
active source: the Graphics Gems compound-edge and Seidel implementations,
Maisonobe's ellipse grant, the RandomKit and MurmurHash notices, the
retained licensed Warren arithmetic, Wills's radial-layout paper and
Expat's CC0 SipHash file. The [label review](../graphviz-link-inputs/rtree-hilbert-review.md)
distinguishes the licensed expression from the removed commentary. The
Patchwork comment names Graphviz's internal `lib/fdpgen/layout.c` as its
donor. The old R-tree and LU/inversion objects are absent from the active
linker set. Source-only files still carry their applicable terms in the
revision 7 archive.

Graphviz's [published licence](https://graphviz.org/license/) applies
EPL terms to Graphviz. The 17 scoped VPSC files retain their original
CPL notices and use the previously elected successor route recorded in
the inventory. The separately maintained Adaptagrams implementation has
different terms. The preferred archive and original EPL, CPL, MIT,
and other scoped texts remain available through revision 7. EPL-2.0 §3
requires a reasonable path to the covered source and protects recipient
rights when executable copies are distributed. Preserve the source link,
warranty and liability text and copyright notices in the signed build.
EPL-2.0 §4 addresses certain claims caused by a commercial distributor's
own acts or omissions and excludes IP infringement claims. The technical
review does not determine when a future commercial offering falls under
that provision. [EPL-2.0](https://www.eclipse.org/legal/epl-2.0/) ·
[CPL-1.0 and the steward's successor notice](https://www.eclipse.org/legal/cpl/cpl-v10.html)

## Mermaid

The exact [generated-runtime replay](../mermaid-generated-runtime/README.md)
passed against the publisher map and current installed-source resource.
The original 3,980 parser positions, 74 package notice records and
existing Jison, Babel, esbuild and Webpack dispositions are preserved.
The string that credits `CRp.drawArrowhead` repeats Cytoscape's own
NaN/null guard from its Canvas renderer in the WebGL renderer. The
js-yaml `nb-char` citation describes YAML's character grammar. Its
JavaScript character predicate implements that grammar. The CoSE
procrustes reference identifies the standard orthogonal transform
applied with the already attributed singular-value decomposition.

The independent review found six further Cytoscape routines with
Wikipedia pseudocode credits present by
[the October 2015 Cytoscape commit](https://github.com/cytoscape/cytoscape.js/tree/d527744a14c508e4e89ad29969237068579b4158/src/collection/algorithms).
Their 1,957 mapped positions survive the MostlyText overlay. The respective
published-reference revisions, source line ranges, runtime bytes and
comparisons are in [the route ledger](../mermaid-generated-runtime/cytoscape-pseudocode-review.json).
The reviewed BFS/DFS, Kruskal and closeness routes share the standard
method or formula with the articles and use Cytoscape-specific input
handling and code. A*, Floyd–Warshall and Bellman–Ford share closer
control flow or diagnostic wording. The historical copying event and
scope of a separate grant remain unproven for these three.

The static caller review found no direct usage by Mermaid's CoSE-Bilkent
or fCoSE paths. Cytoscape's own optional APIs and other layouts still
refer to some of the routines, so no general reachability claim follows.
Prove the supported Mermaid layouts and remove the unused routines from
the emitted bundle, or use independently sourced implementations where
the calls are needed. That change requires exact map and offline diagram
replay. The source-only revision 8 proposal contains no new Mermaid bytes.

## Release gates

The ordinary inventory check and all 409 compliance tests pass. Strict
compliance still has five findings on this local candidate: the planned D2
source offer, the D2 provenance and open-review entries, and the Mermaid
and Viz.js aggregate entries. The unchanged release checker continues
to require the installed signed artifact and all applicable verified
offers. The final exact app still needs its source, notice, renderer and
font checks. No notarization or app distribution is part of this proposal.
