# Graphviz link-stage archive and object evidence

Two hosted builds capture the actual wasm-ld map and archive extraction reasons
while producing the same complete 1,173,021-byte backend as the published npm
input, SHA-256 `d2d18f488ffbf12fd3ae68d3899d6911051b9bfc3b4240eebe9883ca17d58903`.
This supplies concrete linker inputs for the independent compiler/runtime review.

The [captured receipt](result.json) is from
[run41850608058](https://github.com/Joncallim/mostlytext/actions/runs/41850608058),
source `c367af8b8bf9a8e19e86dc9874f4abbcb53434f9`. The earlier
[run41850441841](https://github.com/Joncallim/mostlytext/actions/runs/41850441841),
source `6653ed2e`, also passes. Every stable map/extracted archive-member identity
agrees between the two runs. Raw diagnostic hashes differ because compiler
temporary paths differ; original bytes are retained and never normalized into
equality. Both runs' ZIPs, image inspection and complete logs are retained at
`/Volumes/Fast SSD/CORTANA-Builds/graphviz-link-inputs-20261104`.

## What the files establish

- [backend.map](backend.map): 9,874 rows after its header, referencing 426 distinct
  archive/member pairs across 17 archives at the wasm-ld output stage.
- [why-extract.tsv](why-extract.tsv): all 577 reason rows, naming 457 distinct
  extracted archive/member pairs; no unparsed extracted inputs in this capture.
- The map has 32 member pairs without an extraction row, while extraction names
  63 without a map record. These sets are preserved separately; they are not
  silently reconciled or treated as equivalent retention claims.

| Archive family in the map | Distinct mapped members |
|---|---:|
| Graphviz's eight archives plus Expat | 204 |
| libc/libc_optz | 184 |
| compiler-rt | 16 |
| libc++-noexcept | 10 |
| libc++abi-noexcept | 8 |
| dlmalloc/noexit/stubs | 4 |

The complete path/member lists and every extraction reference/symbol are in the
receipt. A library name identifies an input archive; it does not independently
decide a per-file licence. These diagnostics describe **wasm-ld before subsequent
Emscripten/Binaryen processing**. They do not prove every extracted or mapped
member survives final optimization, establish a unique original historical build
or complete the independent corresponding-source/rights review. In particular,
the concrete libc++/libc++abi inputs warrant their own source/text reconciliation;
the earlier compiler-rt/root notices are not relabelled as exhaustive coverage.

The later [finite union index](union-review.json), reproduced by
`python3 compliance/evidence/graphviz-link-inputs/audit_union.py`, pins the
receipt and lists **all 489 distinct candidate pairs**, with separate map and
extraction flags: 201 Graphviz, four Expat, 17 compiler-rt, 13 libc++, nine
libc++abi and 245 other Emscripten sysroot members. Every pair remains marked
`review-required` for per-file terms. This is a complete candidate *list* for
the two captured archive diagnostics, not a complete source/permission review.
Direct objects, generated parser source, Emscripten JS glue and inline/template
headers also need their own source and obligation mapping. Existing root
notices are preserved conservatively; no missing per-file notice is excused
because a particular object may have been optimized away.

`source_candidates.py` separately scans the digest-pinned Graphviz 16.0.0,
Expat 2.8.4 and Emscripten `263db4cf` source archives. It finds at least one
same-basename source candidate for each of the 489 archive members: 382 have
one candidate and 107 have several. Libtool object prefixes and generated
lexer/parser suffixes are handled explicitly. The resulting
`source-candidates.json` names each candidate, its complete file SHA-256,
any SPDX line found in its first 4 KiB, and its archive digest. A
basename match is an investigation lead, **not** compiler-image correspondence
or a licence determination. Exact image-file hashes, build-rule selection,
per-file terms and headers remain to be checked before a source offer can be
approved. The Emscripten source reference is separately retained with SHA-256
`d34ff1cb0ab99f74c0aefd4641f7a514754f2f6218d540d135ef1cf8467b08ba`;
it is not assumed to equal every file in the tagged compiler image.

The [pinned Automake source-route mapping](build-rule-mapping.json), reproduced
by `map_graphviz_build_rules.py`, narrows all 16 multiply named Graphviz objects
using source-library lists and plugin/aggregate link rules in the exact
Graphviz 16.0.0 archive. Six repeated names, including the neato/VPSC `block`
and `constraint` objects and two aggregate-library collisions, have additional
unique-symbol corroboration from the captured linker map and source bodies.
Three are generated C files; their `.y` or `.l`
inputs and build-rule digests are recorded alongside the distributed C source.
This reduces the overall same-basename candidate ambiguity from 107 to 91; it
does not reproduce compiler object bytes, prove post-optimization retention,
settle inline/header terms, or clear any per-file obligation. The source-review
package checks the mapping against the pinned archive before copying it.

The [pinned Emscripten source-route mapping](emscripten-build-rule-mapping.json),
reproduced by `map_emscripten_build_rules.py`, narrows the remaining 91
multiply named sysroot archive members. Its input is the exact Emscripten
`263db4cf` source archive. The selected `tools/system_libs.py` is byte-identical
to the file in the verified compiler image; source candidates are also bound
to that image by the comparison below. The rule selects 82 musl sources from
`libc`'s source walk, five explicit `libc` sources, two compatibility sources,
one `libc_optz` source and one `libdlmalloc` source. The direct `mktime`,
`pthread_sigmask`, `raise` and `sigaction` sources are selected instead of
same-named musl files excluded by the rule. This resolves the 107 basename
ambiguities at the **source-route** level. It still does not reproduce object
bytes, determine compiled variants or final optimized retention, or complete
per-file/header/JS-glue terms and source-offer approval.

The [single-basename build-rule mapping](unique-build-rule-mapping.json),
reproduced by `map_unique_build_rules.py`, checks the other 382 source leads
against the pinned Graphviz/Expat build lists or Emscripten library source
rules. The 193 Emscripten leads also match exact compiler-image source bytes.
Graphviz aggregate links follow direct source-library references and the
configured VPSC link. The installed neato plugin's Automake rule consumes
`$(IPSEPCOLA_LIBS)`. The pinned `configure.ac` substitutes the VPSC convenience
library for that variable when IPSEPCOLA is enabled, corroborating the five
single-basename VPSC routes in the captured link union. The checks establish
source-selection evidence. Compiled-object identity still requires review.

The [selected-source review index](selected-source-review.json), reproduced by
`select_source_review.py`, joins all three build-rule mappings with the
existing exact source/header signal index.
It accounts for all 489 archive/member pairs: 201 Graphviz, four Expat and 284
Emscripten-side. Every row carries its candidate source archive/path/digest,
route basis, SPDX text found in the source header (if any), and captured
copyright/licence signals. It also binds the direct Viz.js `viz.c`, `pre.js`
and original Dockerfile to the publisher source archive and recorded build
inputs. The link-map diagnostic Dockerfile differs from the original by its
capture flag; the index identifies the original recipe.
The index is a finite **review queue**, not a grant determination: 227 nominated
sources have no licence/copyright signal in the scanned header, so root texts,
inline headers, generated glue and independent per-file interpretation remain
necessary. All 489 candidates have a pinned source-route lead. Compiled-object
correspondence and optimizer retention remain unproved. The
unpublished package assembler re-derives the basename leads from the pinned
source archives and link union, checks the build rules, then rechecks this index.

The [compiler-image source comparison](image-source-comparison.json) advances
that boundary for the Emscripten-side candidates. The replay first verifies
the complete recorded image graph and all four raw layers, then reads the
actual image overlay without applying a root filesystem. All **402 distinct
candidate source paths** for the 284 compiler-rt, libc++, libc++abi and other
sysroot archive members are present and byte-identical to the pinned
Emscripten source reference; there are no selected-file overlay events. Each
comparison records the image layer and complete file digest. Reproduce with
`compare_image_source.py --inputs /path/to/viz-compiler-image --emscripten-source /path/to/emscripten-263db4cf.tar.gz --output /tmp/image-source-comparison.json`
and compare the output to the committed JSON. This binds candidate *files* to
that image/source revision. The source-route mappings above narrow the 107
multiple candidates; compiled object bytes and build variants, final retained
code, inline/template headers and per-file licence terms still need review.
Graphviz/Expat source files are outside the compiler-image comparison.

The [candidate notice packet](candidate-notices.json), reproduced by
`prepare_candidate_notices.py` from the pinned Emscripten source archive,
conservatively adds the complete LLVM libc root text (modern Apache/LLVM and
legacy University of Illinois/NCSA terms) for 110
possible source files, the distinct mimalloc MIT text for a possible `libc.o`
source, the complete musl `qsort.c` permission/modification comments, and
seven distinct Sun math permission comments covering 17 possible files.
Each selected source file is checked against this index's pinned digest; the
402-file image comparison independently binds the source reference to the
actual compiler image. `qsort.o` and `libc.o` each have another basename
candidate, so these notices are included without claiming those implementations
were selected. The complete musl root text remains in the notice bundle.
This packet advances specific per-file notice coverage; it does not clear
every candidate, inline/template header, generated parser or JS glue term.
The [all-file signal index](file-license-signals.json) is reproduced by
`audit_source_license_signals.py --inputs /path/to/graphviz-source-inputs
--emscripten-source /path/to/emscripten-263db4cf.tar.gz`.
It verifies the pinned archives and candidate digests, then records SPDX,
copyright and licence signals in the first 16 KiB of all 616 possible source
files. It is a triage index, not a term determination. For example, both
`exp.c` and `exp_data.c` carry Arm Limited 2018 MIT headers; their exact
object selection and per-file notice treatment remain in review.

The [additional scoped notice packet](additional-notices.json) now preserves
the complete Graphviz `cpl1.0.txt` and exact headers from nine VPSC/neatogen
source candidates plus eight related headers. Eleven candidate archive
members point to those source files. The file comments name the CPL.
The active compiler's dependency capture identifies 26 Expat project inputs.
One is the configured header, 24 carry file-level MIT terms, and
`lib/siphash.h` carries CC0-1.0 and its original implementation credits.
The packet retains 20 additional MIT openings and the SipHash opening
alongside the four earlier Expat source notices and the canonical CC0 text.
Fourteen Emscripten candidate headers credit The Emscripten Authors in
2019–2026 and point to the existing MIT/NCSA root text. Two musl math headers
credit Arm Limited 2018 and point to the existing musl MIT text. The package
assembler reruns the dependency comparison and exact extraction. The 58
included comments conservatively cover the selected inputs. Exact object-to-source rules, inline/template retention,
generated parser/JavaScript glue terms, CPL/EPL interpretation and final
optimized retention remain open.

The map has one direct `.o` input outside the archive/member union:
`/tmp/emscripten_temp_qoqz6zsd/viz.o` (27 symbol rows). The pinned
[link receipt](result.json) names the corresponding 5,274-byte `viz.c`
context input, SHA-256 `98a136782d13a293f2ecea4f5f7e0dbf7f5ee34ccc7c5d1da6cb07cfad7d1492`.
This identifies the direct input; inline headers and emitted glue still need
their own review.

## Build and trust boundary

The source/image and original five-file preparation remain those of the
[byte-identical backend reproduction](../graphviz-backend-reproduction/README.md).
A separate context adds exactly one emcc argument:
`-Wl,-Map=/output/backend.map,--why-extract=/output/why-extract.tsv`.
Removing it restores the original recipe byte for byte. Every compiler,
optimization, library order, export, working directory and runtime flag remains.
LLVM's [WebAssembly option definitions](https://github.com/llvm/llvm-project/blob/llvmorg-21.1.6/lld/wasm/Options.td)
and [map-format regression](https://github.com/llvm/llvm-project/blob/llvmorg-21.1.6/lld/test/wasm/map-file.s)
are format references; no SDK LLVM version is inferred from those links.

Only ephemeral hosted Linux executes the build. RUN network and shared cache are
disabled; the checkout is read-only with no persisted credential. No owner data,
secret/SSH forwarding or build-container host mounts are provided. A 45-minute
limit applies. The comparator reads bounded regular files and never loads the
generated JS/WASM. Artifacts contain public text diagnostics/JSON/logs only; no
runtime binary, source-review archive or app is published. Raw sidecars are
preserved before format parsing so a failed parse retains its actual evidence.

## Offline verification and replay

```sh
python3 compliance/tools/verify_graphviz_link.py
python3 -m unittest compliance.tests.test_graphviz_link -v
```

The verifier checks the receipt byte pin, exact raw sidecar hashes, all current
source/image/recipe/tool/output bindings and a complete recomputation of the index.
Controls reject changed/malformed/oversized data, lost reason rows, false equality,
recipe substitutions, altered stage/scope/hosted identities and rights claims.
Unknown extraction inputs remain visible instead of being silently discarded.

To prepare retained public inputs into new owned scratch without execution:

```sh
python3 compliance/tools/capture_graphviz_link.py prepare \
  --inputs /path/to/graphviz-inputs --output /path/to/new-owned-preparation
```

The explicit `--download` option captures the four pinned archives. After merge,
`gh workflow run graphviz-link-inputs.yml --repo Joncallim/mostlytext --ref main`
starts the hosted diagnostic replay. Unsupported flags or any changed complete
backend bytes fail; no build/source patches or output normalization are allowed.

Product, inventory, notice/SBOM, pins, source-offer states, original proof bytes
and release predicates remain unchanged. Independent per-file/grant and complete
source approval, separately authorized source publication/anonymous retrieval,
native and exact signed-artifact acceptance remain open in the owning issues.

### Allocator source and notice

The extraction trace binds `emscripten_builtin_malloc` to
`libdlmalloc.a(dlmalloc.o)`. The map independently identifies that member.
The pinned Emscripten archive and the compiler-image filesystem contain the
same `system/lib/dlmalloc.c` bytes, as recorded in
`image-source-comparison.json`. The distribution now preserves the exact
Doug Lea public-domain declaration from the source. The Emscripten root
record continues to cover its additions. The declaration is scoped to the
allocator and the proof ends at the recorded link stage.

## JavaScript import licence coverage

The [import record](js-import-source-map.json) reads the 25 bindings in the
pinned Viz.js backend's import table. One is Viz.js's own error callback; 24
resolve to five Emscripten JavaScript library files selected from the verified
compiler image. The source copies match the image byte for byte. The
`fd_write` route is the C library implementation with filesystem stream lookup.
Each file carries an MIT header; the distribution includes these exact headers
and the complete Emscripten root grant. The Graphviz source-review builder
checks the record with the source archives and compiler layers. This covers
the named import table. Generated startup/support code outside the table,
inline/template inputs, and the wider native obligation review are separate.


The startup source audit also checks five main-module functions and three
filesystem/terminal hooks against the exact files from the compiler image.
See [the startup receipt](js-startup-source-map.json) and its verifier.
[The scoped grant readback](vpsc-grant-scope.md) identifies the exact CPL VPSC
files retained across Graphviz's EPL change and the separate Adaptagrams
reference. Distribution interpretation and whole generated/native coverage
remain tracked separately.

The [generated parser review](generated-parsers-review.md) binds the released
DOT parser, HTML parser and Flex scanner to 21 exact initialization tables
in the predecessor WebAssembly resource. The replacement’s [current table receipt](../graphviz-label-remedy/current-parser-tables.json)
confirms the same 21 exact bodies at their new offsets. The historical source package validates its receipt against
the generated and preferred sources, link traces and scoped skeleton terms.
Exact function-level correspondence and the remaining native input reviews
are still tracked separately.

## Active renderer after the label-index replacement

The [Active link capture](https://github.com/Joncallim/mostlytext/actions/runs/46617312899)
matches the current backend hash. Both the map and extraction sets remove the
four historical R-tree objects and add only `libgvc.a(spatial.o)`. The complete
union changes from 489 to 486. The existing sysroot and Expat object candidate
membership is unchanged. The entire generated backend JavaScript outside the
single embedded WASM literal is byte-identical, so the verified JavaScript
source and notice routes still apply. The [active receipt](active-renderer-link-delta.json)
records member set differences and raw sidecar digests. Map stages do not
assert exact optimized Wasm retention of every candidate.

[The compiler-header ledger](compiler-header-sources.tsv) additionally binds
all 1,355 regular source-side header/template inputs in the Emscripten system,
libc++, libc++abi and compiler-rt include trees to byte-identical files in the
pinned image. The first bounded read exceeded its 512 KiB cap on the 5,094,083-byte
`arm_neon.h` compatibility header. The verified retry used an 8 MiB bound.
This broad input capture includes architecture-specific and optional headers.
Its [receipt](compiler-header-sources.json) establishes source correspondence
for the archived header scope, with no assertion about exact inclusion in the
compiler’s generated sysroot cache or the optimized rendering binary.
