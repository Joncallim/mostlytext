# Graphviz parser and scanner code in the shipped renderer

The active Graphviz WebAssembly contains all 21 source-matched tables for
the generated DOT parser, HTML label parser and DOT scanner. The
[function receipt](current-parser-functions.json) additionally records the
three optimized bodies that use those tables. The original body offsets,
lengths and digests identify them in the shipped resource.

| Function index | Generated sources | Evidence |
| --- | --- | --- |
| 293 | `lib/common/htmlparse.c` | All seven HTML parser table offsets. The translation table is read on the HTML label path. |
| 718 | `lib/cgraph/scan.c` | All seven Flex scanner table offsets. A long DOT comment exercises the refill path and reads the scanner character-class table. |
| 902 | `lib/cgraph/grammar.c`, `lib/cgraph/scan.c` | All seven DOT parser and all seven scanner table offsets. Both table families are read in the same optimized body during DOT parsing. |

The [pinned link capture](https://github.com/Joncallim/mostlytext/actions/runs/46919366845)
places `aagparse`, `aaglex` and `yy_get_previous_state`, and `htmlparse`
under their original archive members before optimization. The final bodies
are identified by their table operands and verified execution. Link offsets
belong to the pre-optimization binary.

The offline replay uses counters before four actual load instructions in
a temporary copy of the exact Wasm payload. The counters preserve the
original operand stack and their results are read separately from the
renderer. All seven fixtures returned identical results with and without
counters, including ordinary and quoted DOT, a valid and malformed HTML
label, a 40,000-character comment, incomplete DOT, and a valid diagram
after the errors. Ordinary DOT did not read the HTML translation table.
The long comment exercised the separately emitted scanner helper.

The first entry-counter experiment observed the HTML-containing function
also called for plain labels. The targeted load controls distinguish when
it actually parses HTML. The source readback also rejected the patched
wrapper-context archive when it was supplied in place of the pinned
upstream archive. Both first observations are preserved locally.

A separate [source-generation replay](parser-generator-reproduction.json)
recreated the four Bison C and header files byte for byte from the two
grammar inputs. Upstream Flex reproduced the scanner apart from six
self-referential line numbers. The Apple build of Flex reported the same
upstream version but emitted changes beyond those lines. All eight inputs
and generated files match between the official upstream tar and the
current patched wrapper context. The
[table and licence review](generated-parsers-review.md) records the
applicable Bison and Flex conditions. The function
receipt scopes the generated parser and scanner paths described here.
The wider linked-code review and signed-app acceptance remain release
prerequisites.

## Replay

Run [verify-parser-functions.py](verify-parser-functions.py) from the
matching app checkout with the original upstream Graphviz 16.0.0 archive
(`--graphviz-source`), the npm WABT 1.0.39 `package/bin/wasm-objdump`
(`--wasm-objdump`), and a new scratch directory (`--output`). For
`--link-map`, decompress the active `backend.map.gz` from the current
source package or use the raw map from the hosted link capture. The
checked-in plain `backend.map` is historical.

The script checks the tool and input digests and compares the regenerated
analysis and render results to the committed receipt. WABT is a local
evidence tool. The app still ships the original Wasm resource.
