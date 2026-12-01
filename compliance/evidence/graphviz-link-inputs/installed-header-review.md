# Active Graphviz installed compiler headers

The [instrumented compiler run](https://github.com/Joncallim/mostlytext/actions/runs/46625898786)
captured the dependencies from 266 Graphviz and Expat Automake dependency files
and the direct Viz wrapper compile. The backend output still matched the active
release backend, SHA-256
`7102a372b208f2e0515eebcc6ec24c3629d959d4b1d73c9a2567a1a0c17c6aa7`.
The companion [active link trace](active-renderer-link-delta.json) identifies
the changed direct and archive inputs. The dependency graph here describes the installed
compiler headers, including inline and template sources. Graphviz and Expat
project headers remain in their respective source archives. These captures do
not recapture the compilation of the SDK’s prebuilt sysroot archives. It does not measure
which source statements survive final optimisation.

| Installed header set | Count | Corresponding source |
| --- | ---: | --- |
| Emscripten sysroot, direct byte matches | 703 | Pinned Emscripten source archive. The ledger names the selected source file or all exact matches when copies have identical bytes. |
| Emscripten sysroot, generated version header | 1 | `tools/system_libs.py` and `emscripten-version.txt` reproduce all 571 bytes. |
| Clang 23.0.0git compiler resources | 27 | [Clang source at 7b58716d](https://github.com/llvm/llvm-project/tree/7b58716d96c3ae4c0c4e6f72e29b16137bb6224b/clang/lib/Headers). The retained source headers are byte-identical. |

The installed capture recomputes hashes from the file paths listed by the
compiler in the actual pinned-image build. The [capture ledger](installed-header-inputs.json)
records the source and header SHA-256 for every distinct path. The raw
compiler traces are retained alongside it. The [Clang origin record](clang-header-origin.json)
names the object IDs read from the immutable upstream Git commit. Recheck it offline
with `verify-installed-headers.py` and the pinned Emscripten source archive.
The source trees supporting the sysroot link archives are covered separately by
[the image-source comparison](image-source-comparison.json) and the complete
root/selected per-file notices. The [broader header source inventory](compiler-header-sources.json)
additionally checks source-tree copies across the pinned compiler image.

The exact Clang [root licence](clang-header-source/LICENSE.txt) includes the
LLVM exception and legacy notices. Emscripten's `wasi/api.h` in the installed
dependency set records CC0 and the [wasi-libc source revision](https://github.com/WebAssembly/wasi-libc/blob/2c2fc9a2fddd0927a66f1c142e65c8dab6f5c5d7/libc-bottom-half/headers/public/wasi/api.h).
The original header is retained alongside the ledger. Emscripten adds that
origin notice, removes the target guards, disables the static asserts for its
build and makes two spelling corrections. The exact modified header lives in
the pinned Emscripten source archive. All other matched installed header inputs
use the recorded Emscripten, musl, libc++, and LLVM-libc source families and
their retained root terms. This source record covers the current renderer
build without redistributing the compiler container.

The current archive-member source routes are replayed by
[verify-active-link.py](verify-active-link.py) from the retained raw map and
extraction trace and the predecessor’s checked source routes. This produces
486 current source routes in the Graphviz source packet, accounting for the
four deletions, the updated `xlabels.o` and `gvrender_core_pov.o` sources, and the new `spatial.o` source.
The review conservatively retains applicable notices for candidate code rather
than requiring statement-level optimizer retention evidence.
