# JavaScript embedded in D2’s Go renderer

This review covers the in-engine script inputs at D2 revision
[`581c9109`](https://github.com/d2lang/d2/tree/581c91096b62d644fb5168313142c836b7e68e74).
The direct JavaScript files and Brotli copies are embedded by the D2 Go build.
They are distinct from the browser loader’s JavaScript and from Mermaid’s
versions of these libraries. No D2 runtime byte changes in this attribution
update. [result.json](result.json) records the exact sources, retained bytes
and publisher package identities. Run `verify-inputs.py` with the pinned D2
checkout and the package tarballs in the receipt to reproduce the comparisons.

| Retained input | Identified source and notice |
| --- | --- |
| Dagre | Publisher `dagre@0.8.5` shows eight comment substitutions and identical executable lines. D2's adjacent NOTICE and the publisher MIT text are preserved. |
| Graphlib | `graphlib@2.1.8` is pinned in Dagre’s publisher lock. The embedded `index.js` BSD-3-Clause text and the Graphlib package’s distinct MIT text are retained. |
| Lodash | The same lock pins 4.17.15. All 238 readable Dagre module bodies match that package. Browserify wraps module 158 in an explicit global shim. |
| Browser Pack | The readable Dagre distribution contains the full 459-byte `_prelude.js` from the 6.1.0 publisher reference. The package MIT text accompanies the runtime. |
| Rough.js | The upstream 4.0.4 source is pinned at [`35302b8f`](https://github.com/rough-stuff/rough/tree/35302b8f1119ad004b4550f9a4d4162d3d845b0a). D2 retains the complete MIT header and modified JavaScript. |
| MathJax and mhchemParser | The 3.2.2 custom bundle corresponds to the `ad8f5c21` MathJax source reference. Its mhchemParser 4.1.1 header matches 1,143 consecutive source bytes. Both Apache-2.0 licence texts and the named credits are included. Neither publisher package includes a separate NOTICE file. |

## Open source items

- D2 commit [`498a476b`](https://github.com/d2lang/d2/commit/498a476b86ca7ed9c4d0980d44308f8d6f24f081)
  introduced the current custom MathJax bytes. The pinned tree has the output
  and runtime setup. The custom Webpack config and build inputs have yet to
  be confirmed. The official source and package identify upstream material.
- D2’s Rough.js adaptation changes `tokenize`, `linearPoints`, `next`,
  `newSeed` and the final binding. Pin the TypeScript publisher inputs and
  preserve the exact D2 edited JavaScript. An exact transformation from the
  publisher inputs has yet to be demonstrated.
- The Dagre rectangle intersection cites [a mathematical derivation](https://math.stackexchange.com/questions/108113/find-edge-between-two-boxes).
  The post supplies equations and prose. The publisher code implements the
  same branch condition. Keep the origin review scoped to that function and
  determine whether any retained expression needs separate permission or a
  verified replacement. The package MIT licence by itself does not settle it.
