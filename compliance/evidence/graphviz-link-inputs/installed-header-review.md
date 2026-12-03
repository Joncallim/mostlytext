# Active Graphviz installed compiler headers

The [instrumented compiler run](https://github.com/Joncallim/mostlytext/actions/runs/47106907403)
captured the dependencies from 264 Graphviz and Expat Automake dependency files
and the direct Viz wrapper compile. The backend output still matched the active
release backend, SHA-256
`ed3039ab4d38889da7c4e602af456246c62663191edb5178359abd5db3a4a774`.
The companion [active link trace](active-renderer-link-delta.json) identifies
the changed direct and archive inputs. The dependency graph here describes the installed
compiler headers, including inline and template sources. Graphviz and Expat
project headers remain in their respective source archives. The separate
[SDK dependency capture](sdk-dependency-review.md) covers the compiler inputs
used to build the active SDK archive members.

| Installed header set | Count | Corresponding source |
| --- | ---: | --- |
| Emscripten sysroot, direct byte matches | 703 | Pinned Emscripten source archive. The ledger names the selected source file or all exact matches when copies have identical bytes. |
| Emscripten sysroot, generated version header | 1 | `tools/system_libs.py` and `emscripten-version.txt` reproduce all 571 bytes. |
| Clang 23.0.0git compiler resources | 27 | [Clang source at 7b58716d](https://github.com/llvm/llvm-project/tree/7b58716d96c3ae4c0c4e6f72e29b16137bb6224b/clang/lib/Headers). The retained source headers are byte-identical. |

The [capture ledger](installed-header-inputs.json) records the corresponding
source and header SHA-256 for every distinct path in the compiler's default
cache. The first obstacle-routing capture listed direct wrapper dependencies
under the diagnostic cache path, so the verifier refused its partial header
map. The replacement records both dependency rules and verifies that they
differ only by the cache prefix. The captured default-cache header bytes
match their recorded sources. The separate diagnostic build emitted the
same backend bytes. The [Clang origin record](clang-header-origin.json)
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
484 current archive-member source routes in the Graphviz source packet.
The current link excludes the retired Neato `lu.o` and `matinv.o` objects and
binds the replacement `circuit.o` to its reviewed source. The direct Viz wrapper
is accounted for separately by the compiler-input ledger.
The review conservatively retains applicable notices for candidate code rather
than requiring statement-level optimizer retention evidence.

## Notices for the captured headers

The app preserves the seven dated [Emscripten copyright and licence
declarations](../../licenses/graphviz-emscripten-installed-headers--MIT-NCSA.txt)
alongside the complete [Emscripten MIT and NCSA texts](../../licenses/renderer-build-emscripten--LICENSE.txt).
Each opening block matches the source file whose hash is in the capture for
`em_asm.h`, `em_js.h`, `em_macros.h`, `em_types.h`, `emscripten.h`,
`promise.h`, and `wget.h`. The standalone verification command checks both
the header capture and the exact notice in a newly prepared source package.

| Captured paths | Count | Notice coverage |
| --- | ---: | --- |
| Clang compiler headers | 27 | All carry the Apache-2.0 identifier with LLVM exception. The complete pinned Clang root text is distributed. |
| libc++ headers | 644 | 643 carry the Apache-2.0 identifier with LLVM exception. The remaining `__config_site` is the compiler's configuration header with no separate licence marker. The libc++ root licence and partial credits are already distributed. |
| musl headers | 42 | Bound to the complete musl copyright file. The SDK link notice review in `sdk-link-notices.md` records the inherited `bits/stat.h` layout and its upstream comparison. |
| Empty `bits/mman.h` | 1 | All listed alternative source paths are exact empty matches. |
| Emscripten compatibility and forwarding headers | 8 | Covered by the enclosing Emscripten root terms. |
| Emscripten headers with dated notice | 7 | Exact individual notices plus the enclosing Emscripten root terms. |
| Generated Emscripten version header | 1 | Generated from the two pinned Emscripten inputs, covered by the root terms. |
| WASI API header | 1 | The existing CC0 notice preserves the exact WASI origin. |

This reconciliation covers the compiler dependency capture from the current
Viz, Graphviz and Expat compilations. The SDK archive dependencies are
recorded separately. The remaining generated code and final signed-app notice
verification stay open. Revision 2 keeps its original publication bytes.

The [preceding capture](https://github.com/Joncallim/mostlytext/actions/runs/46625898786)
remains part of the revision 3 source record.
