# Notice coverage for Graphviz’s active SDK link routes

The active link route capture in `active-renderer-link-delta.json` accounts for
486 archive members. The [SDK ledger](sdk-link-notices.tsv) binds all 284
SDK members in that capture to source files, SHA-256 digests and the original
notices preserved in the distribution. The verifier reads the pinned Emscripten
source archive and verifies all 284 file digests against the recorded compiler
image readback, including the object identity for each route. It checks each
complete root text and applicable scoped notice in the prepared package. The
same notices appear in the generated app corpus. The other 202 members come
from Graphviz and Expat.

| Source terms | SDK members | Coverage |
| --- | ---: | --- |
| Emscripten | 23 | Full MIT and NCSA texts and AUTHORS. Dated code disclosures and the distinct dlmalloc notice are preserved where applicable. |
| musl | 224 | Full musl COPYRIGHT, 17 active Sun math source files, two Arm MIT notices on math object sources and the Valentin Ochs smoothsort grant. The dependency review adds the Arm parameter header’s notice. |
| LLVM compiler-rt | 15 | Explicit Apache-2.0 with LLVM exception markers, complete root terms and partial credits. |
| libc++ | 13 | Explicit Apache-2.0 with LLVM exception markers, complete root terms and partial credits. |
| libc++abi | 9 | Explicit Apache-2.0 with LLVM exception markers, complete root terms and partial credits. |

Two objects selected from `libcompiler_rt.a` are Emscripten assembly.
The project's [stack limit implementation](https://github.com/emscripten-core/emscripten/commit/3f7d8eeac3c3a650d99f41a15621ceabec4f43d4)
and [native stack operations](https://github.com/emscripten-core/emscripten/commit/528a6ab880f126095ce7f21644cec085971cf90c)
have distinct source history from the LLVM files in the same archive. The
ledger maps those assembly files to Emscripten's terms. The active locale,
thread and memory adapters also map to Emscripten's full notices. The
active map selects musl's `qsort.c` and `libc.c`. The older alternate
mimalloc and LLVM-libc notices stay in the record.

## Inherited stat layout

The first Emscripten [stat layout](https://github.com/emscripten-core/emscripten/blob/1a98be6da542eed4f4b8440b85aeb043ff02aef1/system/lib/libc/musl/arch/emscripten/bits/stat.h)
matches the official [musl v1.1.9 i386 file](https://git.musl-libc.org/cgit/musl/plain/arch/i386/bits/stat.h?h=v1.1.9)
byte for byte, with SHA-256
`07252f0ce315913e2b95f7f0cba6fecc464696743f8b5a3e5988c8a969cfac4f`.
The captured Emscripten header at this checkpoint adds two preprocessor
guards that omit three compatibility fields when building for Emscripten.
Its SHA-256 is
`ac9231d33af9e7036bf8d7bf5016d2f73a79e1f96d2b854a110909c2c618b403`.
The kernel reference concerns a data layout. The inspected file contains a
structure declaration with one explanatory comment, without executable
functions or function-like macros. The [Linux UAPI comparison](https://github.com/torvalds/linux/blob/v6.12/arch/x86/include/uapi/asm/stat.h)
describes the corresponding userspace interface. The exact historical kernel
revision behind the musl comment remains unidentified.

The ledger conservatively covers the union of active link-map and extraction
routes. The [compiler dependency review](sdk-dependency-review.md) covers the
transitive inputs of the active SDK archive objects. Remaining generated
JavaScript scope and final signed-artifact checks stay open.
