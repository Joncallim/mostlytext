# Compiler-stage replay of Graphviz's active JavaScript

The [current backend build](https://github.com/Joncallim/mostlytext/actions/runs/46919366845)
kept ten Emscripten JavaScript intermediates from the exact pinned compiler
image. The final output matches the active 1,166,234-byte backend at SHA-256
`897b19098268daa8aa44ed93062fcc90816a1f72b137b229f520f556100cb471`.
The active renderer reproduction separately binds the composed app resources.

The source archive includes the original JavaScript before optimization,
the post-cleanup JavaScript before WebAssembly embedding and the minified
factory template. The [stage ledger](js-emission.json) gives the hashes of
those three files and the other retained hosted stages. The verifier reads the
native payload literal from a known backend, inserts it at the recorded
placeholder, assembles the factory and expands the recorded Emscripten import
and await markers. This reproduces the complete backend bytes. An independent
decode measured 994,765 WebAssembly bytes and matched the SHA-256 in the
[generated data verifier's receipt](generated-data.json). The standalone
JavaScript replay uses the pinned backend as its source for the encoded
literal. The hosted build remains the proof that the WebAssembly rebuilds.

The initial output links distinct template include ranges and the generated
library body. The earlier statement ledger binds the generated library routes.
Comparing the AST at cleanup and at final emission identifies the same 157
statements, with the finalization changes to the embed, import and await
expressions. The factory contributes three statements.

The original `web_or_worker_shell_read.js` include supplies the reader
assignment. It appears after optimization and in the byte-exact final replay.
Its 2019 Emscripten MIT header matches the pinned SDK source and is distributed
alongside Emscripten's full MIT and NCSA root terms. The initial includes for the
minimum-runtime check, stack check, debug helpers and memory profiler contain
only comments in this build. Their complete original sources remain in the
compiler source archive.

The [preceding capture](https://github.com/Joncallim/mostlytext/actions/runs/46793923679)
remains part of the revision 3 source record.

The [preceding cylinder capture](https://github.com/Joncallim/mostlytext/actions/runs/46802835766)
has identical backend JavaScript outside the embedded Wasm literal.
