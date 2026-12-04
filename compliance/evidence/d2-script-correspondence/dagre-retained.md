# Dagre textbook references retained by D2

The separate Mermaid Graphlib result does not apply to D2. D2 ships the
whole Dagre 0.8.5 browser package with local edits. Three Browser Pack
factories around the older textbook references remain in the
[preferred revision 7 D2 source](../source-offers/revision-7-publication.md).
They contain the executable implementations rather than just initializer
references.

The uncompressed 283,987-byte `d2layouts/d2dagrelayout/dagre.js` is bound
to [source.json](source.json). The offsets below count bytes from the
start of that file. The span includes the separator before the next
factory.

| Factory | Start | Bytes | SHA-256 |
|---|---:|---:|---|
| 5, Dagre feedback-arc bucket list | 5,241 | 1,020 | `34a5deb6c7669a8d0d0b80dde8235ce601cc6ff4dcfae9089e5b61a1b2c350f5` |
| 42, Graphlib Prim implementation | 76,055 | 937 | `31b3251b21be8b532119e3854df1b2e148e5c68aac054d7f187512fefda811b2` |
| 45, Graphlib min-priority queue | 78,352 | 3,707 | `20156c4ec281c271598e48f63ac76e2f175d9deff106cffa3652367358f0563d` |

The 54,115-byte Brotli companion in the same archive decompresses to that
JavaScript and appears once in the exact browser WebAssembly at offset
21,563,057. The uncompressed bytes appear once in each native slice, at
slice-relative offsets 13,113,336 for x86_64 and 12,359,848 for arm64.
The containing resource and slice identities are pinned in
[runtime-receipt.json](runtime-receipt.json).

The bucket list follows the six pointer updates identified in the
[Mermaid queue comparison](../mermaid-remedies/README.md#dagre-feedback-arc-queue).
Reuse that first-party ordered-set and weak-map design for the D2 bucket
list. The min-priority queue explicitly cites Cormen and coauthors. Prim
calls that queue. The caller review below establishes that D2’s layout
does not use Dijkstra, Prim or their priority queue. Exact artifact checks
must show removal or replacement from all three payloads, alongside
deterministic cyclic Dagre and weighted-layout comparisons. A source-only
patch would leave these bodies in the shipped renderer.

## Tested local replacement

The [source projector](../../tools/trim_d2_dagre.py) uses the pinned
preferred script to produce two successor overlay files. Factory 5
uses the ordered-set and weak-map bucket design reviewed for Mermaid.
D2's setup uses Graphlib's graph constructor. The Dagre layout uses
only preorder and postorder from the Graphlib algorithm exports.
The projection keeps those traversals and removes the unused algorithm
exports and the contained Prim, Dijkstra, all-pairs Dijkstra and
min-priority queue factories. It preserves the surrounding Dagre and
Graphlib licence material.

Use Node 26.11.1. Run the projector against an expanded revision 7
preferred D2 source tree, supplying a fresh output directory. Then run
the [layout comparison](verify-dagre-layouts.cjs) with the original and
projected `dagre.js` files. To build the prototype, place both projected
files under `d2layouts/d2dagrelayout` in a disposable copy of the preferred
tree. The Go sources, toolchain and module inputs match the revision 7
replay. The [candidate receipt](dagre-successor.json) binds the resulting
bytes and the observed comparison counts.

The local build reproduced the replacement payload once in the browser
WebAssembly and once per native slice. It rejected a modified input
source before writing an overlay. The standalone JavaScript comparison
matched 240 cyclic and weighted layouts, half with the greedy feedback
queue enabled directly in Dagre. D2's current graph setup does not set
`acyclicer`, so its product fixtures use Dagre's default depth-first path.
The offline browser worker matched compilation and SVG
output on 31 fixtures with Dagre and the same 31 with ELK. Direct calls
to each native bridge matched 30 SVGs and identical rejection of empty
input. The first bridge comparison stopped at the predecessor's empty
input rejection. The corrected comparison treats that response as its
own negative control.

This is a local renderer candidate. Release integration needs a new
corresponding-source manifest and the Go and runtime evidence rebound
to the new renderer, followed by owner-authorized publication and
anonymous verification. Revision 7 remains the matching offer for the
current shipped bytes.
