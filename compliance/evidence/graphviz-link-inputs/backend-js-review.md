# Sources of the JavaScript backend in Viz.js 3.30.0

The [current compiler-stage replay](backend-js-emission-review.md) extends
this historical npm origin review and checks the active renderer's final
JavaScript assembly byte for byte.

The reproduced npm `package/lib/backend.js` is 1,173,021 bytes with SHA-256
`d2d18f488ffbf12fd3ae68d3899d6911051b9bfc3b4240eebe9883ca17d58903`.
Acorn 8.14.0 reads the actual ES module without executing it. The async
`Module` factory has 160 immediate AST children and a separate default
export. The direct child ledger maps each byte range to the named source
route or generation rule. Both the exact pinned Emscripten source archive
and the captured publisher compiler image contain the same 26 relevant
templates, libraries and generator files. Three bound Viz.js inputs
provide the `pre.js` assignments, `viz_errorf` callback and exact requested
runtime exports. They are from Viz.js release revision
`99da545270e6e7b127a5c7ba65974b8a604a6358`.

The ledger accounts for 95 library nodes, 36 template nodes, 10 generated
heap declarations, seven runtime API exports, four direct Viz.js input
nodes, three generated WASM binding nodes, two environment settings, two
empty syntax nodes and the single embedded WASM route. WebAssembly payload
bytes in the string literal are the separate native build, while the JS
loader and decoder are bound to their Emscripten templates. This first-level
accounting does not identify every deeper expression's ancestor, justify
omitting any possibly retained native input, or clear the signed-artifact
or publication gate.

## Scoped Node path code

`src/lib/libpath.js` emits the `PATH` and `PATH_FS` implementations at direct
AST children 57 and 60. The original [Node v0.10.0 POSIX path source](https://raw.githubusercontent.com/nodejs/node/v0.10.0/lib/path.js)
provides an exact split-path regular expression and matching token runs in
six named paths. The longest direct comparisons between the historical Node
source and shipped JS are 90 tokens for `normalizeArray` and 209 for
`relative`. This identifies retained fragments of the Node POSIX path
implementation without inferring a unique historical copy revision.

The packaged Emscripten root `LICENSE` explicitly credits the Node code and
includes its full MIT notice, referring to the former `src/library_path.js`
name. Preserve that existing app notice. The exact historical file's MIT
header and source are retained separately as proof for this scoped mapping.
The review identifies no application dependence on the full Node package.

## Additional Emscripten notices

Keep the exact ten additional dated MIT headers in
`graphviz-emscripten-js-glue--MIT-HEADERS.txt`. Existing import and startup
records cover their separate ten dated source headers. The compact binary
decoder and modularized footer have no standalone file headers and are
covered through the pinned source and Emscripten root terms. The exact
metadata emitters are source-package build inputs. The separate root
Emscripten MIT and NCSA terms and the scoped Joyent notice remain preserved.

The code and comment review found the confirmed Node source route above.
Specification links, unused address helpers and build tools are not
separately claimed as retained components. Deeper native/inline/compiler
scope is still tracked independently.
