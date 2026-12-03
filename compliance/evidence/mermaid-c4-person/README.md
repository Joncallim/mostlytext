# C4 person shape and Mermaid layout references

The shipped Mermaid person-shape renderer credits the C4 model site's
example proportions. The three ratios govern head radius, overlap with
the body, and corner radius. Mermaid draws the figure with its own SVG
and hand-drawn paths, scales it to the label, and clamps the head size.
The [introduction](https://github.com/mermaid-js/mermaid/pull/7842)
also describes the new outline intersections. The site's
[notice at the contemporary commit](https://github.com/simonbrowndotje/c4model/blob/5a58d11ac2113ba6d57e5250d2d1bc730984e5f7/_includes/nav_footer_custom.html)
covers its example diagrams under CC BY 4.0. The scoped credit applies to
the example proportions and names the C4 model creator, Simon Brown.
The comment names the site without identifying an individual diagram.

The reviewed [C4 system context example](https://github.com/simonbrowndotje/c4model/blob/5a58d11ac2113ba6d57e5250d2d1bc730984e5f7/images/examples/SystemContext.png)
shows a circular head overlapping a rounded body. The comparison
checks those three visual features. Mermaid's source supplies the
numerical ratios. The pinned example identifies the image examined
and the credit covers the original site reference. Mermaid generates
its own shape without embedding that PNG.

The [source and runtime record](origin.json) binds 388 map positions,
the 1,284-byte emitted shape, and all three ratios to the current
renderer. The publisher's person-shape TypeScript matches the content
in the official npm source map. The renderer matches the original range
byte for byte. A separate C4 outline-style proposal remained unmerged
and is outside the scoped credit.

## Retained Dagre layout references

- The [network simplex paper](https://graphviz.org/documentation/TSE93.pdf)
  sets out a feasible tree followed by negative cut value selection and
  edge exchange. Graphviz uses an indexed C tree-edge array and scans
  candidates with a search limit. Dagre's linked Graphlib implementation
  builds a tree from its node collection and takes the first negative
  cut edge. Its initial ranking and postorder updates use JavaScript
  Graphlib operations. The compared C routines share the method and
  some vocabulary. The checked Dagre routines differ at the selection,
  traversal, and graph update steps.
- [Forster's crossing reduction](https://michael.forster.pro/publication/constrained-crossing-reduction/constrained-crossing-reduction.pdf)
  describes merging vertex lists and computing their weighted barycenter.
  Dagre uses the same aggregation. Its single traversal maintains a list
  of entries with satisfied incoming constraints and merges groups as
  it processes incoming entries. The paper's full procedure searches
  repeatedly for violated constraints, rewrites affected graph edges,
  then sorts and reinserts vertices.
- The [Brandes and Köpf paper](https://boriskoepf.de/papers/gd01a.pdf)
  describes conflict detection, vertical alignment and four horizontal
  assignments. Dagre uses those concepts. Its horizontal compaction
  constructs a weighted graph of aligned blocks and performs two
  directional scans over dependency lists. The paper expresses this
  stage through recursive placement and shifts within sink classes.

The record covers these particular paper references and the compared
Graphviz 16.0.0 C files. It leaves broader nested provenance and exact
signed-app checks open. The existing scoped Barth–Mutzel–Jünger code
attribution applies to Dagre's separate weighted crossing count.
