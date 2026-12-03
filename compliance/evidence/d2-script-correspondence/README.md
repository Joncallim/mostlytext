# Current D2 source correspondence

The browser and Quick Look use D2 0.1.33 with the earlier ELK, font and curve
patches plus the scoped source changes recorded here. The exact [runtime
receipt](runtime-receipt.json) names the browser loader, WebAssembly and both
Darwin archive slices. The [preferred source manifest](replay.json) records
all 332 members. The preceding runtime and evidence stay in their original
checkpoints.

## Source changes

- The MathJax bundle now builds from official 3.2.2 and mhchemParser 4.1.1
  sources, using the same D2 TeX extensions and SVG output. The D2 setup uses
  the lightweight upstream adaptor. The original browser shims are removed
  from the preferred source and both runtimes.
- Rough.js builds from 4.0.4 TypeScript at `35302b8f`. The tokenizer reads
  explicit match arrays to preserve D2’s renderer behavior. Its MIT terms
  and full original credit accompany the new build.
- Dagre’s replacement finds the first rectangle boundary hit by a ray. The
  earlier Math Stack Exchange reference supplied equations and a branch
  condition. The new code computes a ray time for each axis and writes
  the boundary coordinate exactly. Normal finite output is equivalent
  within floating-point rounding, and the result stays finite for zero-area
  rectangles. In 588 analytic cases, the previous routine produced a
  nonfinite coordinate in 21 degenerate cases. The new routine returned
  the expected boundary point. The maximum finite difference was
  `2.85e-14` in those cases. The complete graph layout remains unchanged
  on the renderer fixture matrix.
- A point-to-segment function used a structurally matching Stack Overflow
  implementation. The new function projects the query onto a unit vector
  and uses either its normal component or the nearest endpoint. The old
  forked hexadecimal snippet is replaced with the Go standard library's
  big-endian word conversion, preserving the allowed syntax and errors.
- The BT.601 luma weights and elementary ellipse equations are documented
  mathematical inputs. The pinned posts describe the geometry in prose
  and equations. D2 retains its own comments, ASCII illustration and Go
  layout implementation. The `IsLight` HSP expression is an actual scoped
  adaptation from the MIT `go-playground/colors` source. `LevelHandler`
  matches the Go slog example and now retains the author's BSD credit.
  See the [additional origin records](additional-origins.json).

## Replay

Run the [source overlay tool](../../tools/apply_d2_script_replacements.py)
against the pinned D2 checkout, after the existing font/ELK/geometry overlays
for a complete build. Supply the original publisher tarballs and pinned
esbuild executable recorded in [source.json](source.json). The original 133-byte
Dagre directory notice is part of the pinned D2 source. Preferred source
includes its unchanged contents. The tool checks originals, package/tool
identities and rebuilt resources before writing. The exact produced
MathJax/Rough/Dagre bytes flow into both output builds. The MathJax and mhchem
npm archives include TypeScript source. The official MathJax Git archive and
Rough TypeScript inputs remain in the source offer review.

The browser comparison uses the actual D2 worker and an asset-only
fetch with the exact WebAssembly file. For every fixture the
compiled result and SVG are compared byte-for-byte. Run it once for `elk`,
`dagre`, and `dagre` with `TEST_SKETCH=true`, using the exact predecessors
and outputs in the receipt. The 31 cases include nested exponents, fractions,
chemistry, aligned and malformed expressions, a D2 LaTeX grid, labelled nodes,
loopbacks, fonts and rounded shapes. `math-grid` is the pinned D2 upstream
regression fixture at `e2etests/testdata/files/grid_with_latex.d2`. The Node
worker checks and direct native C-bridge runs cover renderer fidelity.
The protected signed Preview, Export and Quick Look checks remain separate.

The final comparison produced 31 byte-exact SVGs in each browser mode and
31 byte-exact native results on each of arm64 and x86_64. All fixture hashes
are in [render-result.json](render-result.json). The standalone package was
unpacked and its local module proxy seeded a fresh Go cache with all 16
unmodified modules. The packaged recipes reproduced both renderer hashes
using that cache and the three patched module source trees.

## Nested Go module sources

- The Goja integer power routine now squares with bounded unsigned
  multiplication and returns the same fallback value when the result is
  outside its integer path. The old Gist translated a lookup table and
  fallthrough routine. The comparison covered 547,568 signed integer power
  cases, including size boundaries and Goja’s integer fallback. All matched.
  Replay with `python3 verify-ipow.py GO_ROOT/bin/go ORIGINAL_GOJA_ZIP`.
- The `go-colorful` angle interpolation now selects the bounded angular
  interval and normalizes the final hue. Half-turn ties keep the predecessor
  direction and the public color API stays the same.
- The `csscolorparser` hex routine uses the Go hexadecimal decoder after
  expanding short forms. The existing public parser already normalizes case.
  It preserves the same error outcome and all four supported hex lengths.

The [module ledger](module-overrides.json) binds the three original package
versions and ZIP digests to exact selected source members and the new bodies.
The source-only projection uses those patched members, including package
licences, in place of their original ZIPs. The two color modules are shared
across browser and native. Goja is native only. The [D2 source review
assembler](../../tools/prepare_current_d2_source.py) verifies current browser
and native payload identities. [Anonymous revision 2 retrieval](../source-offers/revision-2-publication.md)
is recorded separately. The remaining compiled Go source and notice review
and signed acceptance stay open.

The three current Go build selections contain the same 1,355 standard-library
files as the preceding audited graph. The [upstream selection ledger](go-stdlib-current.tsv)
records the original bytes and per-target membership. Of these, 1,354 match
the official Go 1.24.6 source release and one generated version file comes
from the SDK. The archive manifest binds the offered bytes. The
[runtime comment projection](go-runtime-source-replay.json) and
[Intel CRC32 fallback](go-amd64-ieee-crc32.json) record the three changed
files in the preferred Go source archive. Existing Sun, Cephes, Fiat Crypto
and Plan 9 notices remain applicable. Additional scoped credits bind Go’s
P-224 reference to the original ecGFp5 MIT grant and the match-skipping
source to Google’s Snappy BSD licence. The [Go encoder record](go-snappy-encoder-origin.md)
adds the separate BSD terms for the Go Snappy adaptation retained in the
browser and both native slices. The source selection is conservative
and can include code removed by optimization.

### Native Client browser error table

Go 1.24.6's browser-only `syscall/tables_js.go` names the Native Client
header and repeats 113 ordered error constants together with their
comments. Its diagnostics mirror 112 of the header messages when casing
is ignored. Go gives `ENOSYS` a separate platform-specific diagnostic.
The [origin receipt](go-browser-errno-origin.json) binds the compared
[upstream header](go-browser-errno-nacl.h), selected Go source, and D2
WebAssembly. The renderer retains all 113 diagnostic strings and a
defined `syscall.Errno.Error` code body. The Darwin builds select
different platform error tables. The source projection checks these
identities and includes the original Native Client BSD-3-Clause text
alongside the Go notices.

The same Go file retains 83 historical syscall constants in the order
and with the values in [Native Client's syscall header](go-browser-syscalls-nacl.h).
The other Go standard-library source files selected for WebAssembly do
not refer to these private names. The source offer preserves their
provenance under the same Native Client licence.

Native Client cites Linux for the errno values below 2048. The receipt
records comparisons with [Linux 2.6.32](https://github.com/torvalds/linux/tree/22763c5cf3690a681551162c15d34d935308c8d7/include/asm-generic)
and the [Linux 6.12 userspace headers](https://github.com/torvalds/linux/tree/adc218676eef25575469234709c2d87185ca223a/include/uapi/asm-generic).
Go and the historical Linux headers share 113 names and numbers, including
80 matching brief labels. The six Native Client-specific numbers and the
order of Go's definitions follow the Native Client table. No Linux header
or implementation is an input to the browser build. The offered BSD text
comes from Native Client. The Linux reference records its own
[userspace-header terms](https://github.com/torvalds/linux/blob/adc218676eef25575469234709c2d87185ca223a/LICENSES/exceptions/Linux-syscall-note).

The selected Go `crypto/x509/pem_decrypt.go` cites OpenSSL's PEM algorithm.
Its fixed Go MD5 loop fills only a key, while the
[OpenSSL reference](https://github.com/openssl/openssl/blob/f9885acc8cd1403afcd09570c89a009e8bd1dc19/crypto/evp/evp_key.c#L115)
implements a general digest and iteration count, writes both key and IV,
and handles C digest errors. The shared formula and cipher metadata explain
the comparison. The three compiled targets have X.509 positive-control
symbols and no named legacy PEM derivation, encryption or decryption function.

The [Go Huffman table review](go-inflate-table-origin.json) compares the
retained inflater with its original 2009 Go implementation, the
[2013 Go table change](https://github.com/golang/go/commit/ebf35167eed54afb75332f879351dffdc5615e5d)
and the period [zlib 1.2.7 source](https://github.com/madler/zlib/blob/30a1c7065dc1dc2c2ed68ed403792b660bfdd805/inftrees.c).
The Go change credits zlib's two-level lookup design. Go keeps its existing
per-length code assignment, selects a fixed nine-bit root, reserves equal-size
overflow tables and reverses each canonical code before filling entries by
symbol. The C reference sorts into a workspace, sizes sub-tables using the
remaining codes for each prefix, and advances an already-reversed counter
inside its fill loop. It stores an operation, bit count and value as three
fields. The compared source supports a design citation with Go's separate
implementation. Both native slices and the browser WebAssembly retain the Go
table constructor.

### Unicode bidirectional reference ports

The Go 1.24.6 source offer includes two files from vendored
[`golang.org/x/text` v0.21.0](https://github.com/golang/text/tree/v0.21.0/unicode/bidi).
They port the Java paragraph and paired-bracket reference implementations.
Both Go files preserve commentary and control flow from the
[2013 references](https://www.unicode.org/Public/PROGRAMS/BidiReferenceJava/archive-2013-09-16/).
The 63-entry pairing limit matches the updated Java reference published for
Unicode 8. The [origin record](go-unicode-bidi-origin.json) pins the two
source generations, the Go module files and their original terms.

The Java files apply Unicode's [Terms of Use](https://www.unicode.org/copyright.html)
to the code. Those terms define programs in this directory as Unicode
Software and apply [Unicode License v3](https://www.unicode.org/license.txt).
The source offer preserves the original IBM, Google, ASMUS and Deepak Jois
credits, the complete Unicode licence and the existing Go vendor terms.
The browser retains two bidi lookup functions and both native slices retain
three. The comparison recognized their `vendor/` prefix and found no named
paragraph or bracket routine from either adapted file. The notice covers the
two Java ports in the source archive. The symbol evidence covers named
functions and does not measure inlined code.

## Retained standard-library adaptations

The [binary and source record](go-retained-origins.json) compares the exact
Go 1.24.6 files from the public D2 source package with their historical
references. The browser symbols resolve through the Go program counter and
WebAssembly element tables to defined code bodies. The native symbols refer
to the exact archive slices in the runtime receipt.

- **curve25519-dalek.** Go's scalar implementation cites the pinned Rust
  non-adjacent form routine. The implementations share the five-word input
  buffer, cross-word window extraction, carry handling and signed digit
  step. Go adapted the routine's types, bounds checks and byte reading. Its
  code body is present in WebAssembly and as a text symbol in both native
  slices. The exact revision's BSD-3-Clause licence and nested Go licence
  are included in the app notices and current source-package recipe. The
  [non-adjacent form change](https://github.com/dalek-cryptography/curve25519-dalek/commit/7e0ddf6b98ea1b357d1653eae31e797789501849)
  is by Henry de Valence. Brian Smith's separate file-header credit traces to
  [scalar inversion](https://github.com/dalek-cryptography/curve25519-dalek/commit/91a7c641c26c79a653130f0a319439145026c1b6).
- **Rijndael.** The original AES attribution in Go matches the notice in
  the pinned NetBSD copy of the December 2000 reference. All eight lookup
  arrays match that comparison source, covering 2,048 table entries. The
  generic encryption, decryption and key expansion routines have distinct
  code bodies in WebAssembly and text symbols in both native slices. The
  public Go source carries the original authors’ public-domain declaration,
  their full disclaimer and Go's own BSD licence.
- **SLEEF.** Go's June 2010 import and its 1.24.6 AMD64 file retain the
  same four cited constants and the same permission quoted from Naoki
  Shibata's early README. The AMD64 archive contains the matching
  `exprodata` and `math.archExp.abi0` symbols. The arm64 symbol uses a
  separate assembly source. Shibata's version history records the later
  Boost relicensing. The exact early release Go used is unknown.
- **Keccak.** Go cites `Keccak-inplace.c`. The Keccak team's archived 3.2
  release names the implementers and uses CC0 for that file. The generic
  code is defined in WebAssembly and present in the arm64 archive. The
  AMD64 archive uses the generated assembly from Go's pinned Avo port.
  The [assembly replay](go-keccak-source-replay.json) links the generator
  to the original Go port and the Keccak team's 2015 GNU assembly. The
  source header names the implementers and dedicates the code under CC0.
  The first 36 normalised macro instructions match the original Go port.
  The Go 1.24.6 generator reproduced its entire assembly file, including
  the generated header when invoked with the recorded output filename.
  Avo emitted the assembly during generation. Its emitter module inputs
  are separate from the Go package selections used to build D2.
  The [current attribution record](go-keccak-attribution.json) binds both
  donor dedications and the CC0 legal text to the two exact Go sources,
  the browser code body and the two native slice symbols. The 3.1 and 3.2
  reference archives have identical `Keccak-inplace.c` bytes.
- **Bit Twiddling Hacks.** Go's page-scavenger routine credits the
  byte-detection technique and includes a short quotation from the
  accompanying explanation. Sean Eron Anderson's page dedicates its
  individual code snippets to the public domain and reserves copyright
  on the descriptions. The preferred source replaces the quoted prose
  with a short description of the operation and retains the citation.
  The [replay record](go-runtime-source-replay.json) pins the replaced
  source range by hash and keeps the executable lines at their existing
  positions. The corrected source produced byte-identical browser Wasm,
  a byte-identical universal archive and the same generated C header.
  Each product still contains the compiled routine. The public revision 2
  snapshot predates this correction.

This scope adds the specific Dalek notice without changing either renderer.
The revision 2 public archives and retrieval receipts are historical
snapshots and retain their original bytes. The revised package and notice
distribution remain pending the combined review and publication.

## HSLuv in the Go-Colorful source offer

The D2 preferred source carries Go-Colorful 1.2.0, including its
`hsluv.go` file. The file credits the [HSLuv-Go implementation](https://github.com/hsluv/hsluv-go/tree/a29f6990a3be79fefb4470f2a0b9a4d076949577)
and adapts the input range for saturation and lightness. Six matching
function bodies and the exact preferred file and upstream licence digests
are recorded in [go-colorful-hsluv.json](go-colorful-hsluv.json).

The source-package recipe preserves Alexei Boronine’s original MIT text
alongside the complete Go-Colorful licence. The browser WebAssembly function
table and both native archive symbol tables showed no named HSLuv/HPLuv
routines. The scoped notice follows the distributed source file; the symbol
check does not assert absence of all inlined code.

## Hacker's Delight arithmetic in the Go source offer

Go 1.24.6 credits Henry S. Warren, Jr.'s *Hacker's Delight* for two
routines in `runtime/softfloat64.go`. The archived `mulhu` and `divlu2`
have matching multiplication and division steps. Go uses twice the
digit width, changes the normalization routine and returns both output
words. The signed `muli64` in `x/image v0.20.0` explicitly cites Go's
unsigned implementation. The matching signed comparison is `mulhs`.

[The author's archived permissions](https://web.archive.org/web/20060108180340id_/http://www.hackersdelight.org:80/permissions.htm)
cover the code published on the site. The grant distinguishes the site's
prose and figures. The scope here applies to the matched routines. The
source offer carries a credit with the archived grant link and records the
[exact files, comparison and source identities](go-softfloat-warren.json).
The compared routines did not resolve to separate named bodies in the
three checked D2 products. The offer nevertheless carries both verified
source files and their notices. This review did not change executable code.

## Scoped xerrors and oval references

The pinned xerrors formatter credits the
[Go printf analyzer](https://github.com/golang/tools/blob/36563e24a2627da92566d43aa1c7a2dd895fc60d/go/analysis/passes/printf/printf.go).
The [source record](xerrors-printf-origin.json) identifies the originating
xerrors change and the compared ranges. Both scan a format string by parsed
width and hand off percent-prefixed slices. The xerrors code has its own
`%w` rewrite rules. Preserve the distinct 2009 Go Authors' BSD text with the
source archive alongside xerrors' 2019 BSD text. Separate routine names for
this parser and its formatter were absent from the inspected WebAssembly and
native slices. The source archive carries its verified source and both grants.

D2’s `shapeOval.GetDimensionsToFit` cites an
[ellipse dimension derivation](https://stackoverflow.com/questions/433371/ellipse-bounding-a-rectangle).
The Go source, SHA-256
`30cc476d240ada5ad36b406beb33a07488f355f2f0328174388024389099319b`,
uses the square-root-of-two scale for both padded dimensions. This is the
factor obtained by substituting a rectangle corner into the normalized ellipse
equation. Its Go code applies padding, rounding and an aspect-ratio limit.
The renderer's retained shape routine and the cited mathematical method
are the scope of this comparison.

## HTML and protocol registry data in the split D2 renderers

The [data origin record](registry-data-origins.json) binds the pinned
`x/net v0.35.0` and `x/text v0.22.0` sources to browser lookup bodies and
both native archive slices. Both native slices also retain named data
symbols for the HTML entity maps, the atom table and a language table.

**HTML.** All 2,229 active `x/net` entity map entries agree with the
[March 2018 WHATWG data](https://github.com/whatwg/html-build/blob/015ce34f5a5a7766503c39f6b8aef224e08098e3/entities/out/entities.json),
which is byte-identical to the current published JSON checked in this
review. `x/net` comments out the other two entries. The atom generator
explicitly credits the April 2018 HTML indices for names and attributes.
It also carries compatible historical and additional names. The first
generator replay produced different hash placement under automatic random
seeding. With the pre-Go-1.20 deterministic default seed, Go 1.24.6 regenerated the
complete 368-name table byte-for-byte. The notices preserve the specific
[2018 WHATWG licence and copyright](https://github.com/whatwg/html/blob/5b653a9145425b32a4f1c78ffb1a1bda7fde9a6b/LICENSE)
and name the Go projections.

**Protocol registries.** All 258 generated MIB identifier names and numbers
agree with IANA's Character Sets XML. The pinned language generator directly
reads the Language Subtag Registry and combines its fields with CLDR. Both
data sets are listed in the [IANA protocol registry index](https://www.iana.org/protocols)
and covered to the extent stated by the
[IANA/IETF joint CC0 declaration](https://www.iana.org/help/licensing-terms).
This credit does not apply to linked RFCs or other standards. Go's own
notices and the distinct CLDR terms still apply.

The same language generator also reads IANA's
[Top-Level Domain Registry](https://www.iana.org/domains/root/db) to set
boolean ccTLD flags from two-letter path labels. Both native slices retain
the named region table and `Region.TLD` method. All 255 flags match a
[December 2017 Root Zone Database capture](https://web.archive.org/web/20171208220418id_/https://www.iana.org/domains/root/db)
under the pinned generator's two-letter path filter. That capture sets
the historical compatibility target.

The source package now provides an independent reproduction from
[CC0 Wikidata structured labels](https://www.wikidata.org/wiki/Wikidata:Licensing).
The [snapshot](cctld-wikidata-snapshot.json) pins 260 revisions of Wikidata
items typed as country-code top-level domains. It includes the literal
query and the exact compressed query response. The replacement takes its labels from these structured records and excludes
five outside the historical compatibility target. The projection discards every prior
ccTLD bit, sets it from the selected labels and checks the entire resulting
Go file byte-for-byte. It reproduces all 255 set flags and the complete
file. The archived build instructions put the independently regenerated file
into the disposable module cache before either build. The browser
WebAssembly, universal Quick Look library and C header rebuilt from that
cache match the shipped bytes. To check the source projection offline, run
`python3 build/project_d2_cctld.py original-review/modules/14/source.zip evidence/d2-script-correspondence/cctld-wikidata-snapshot.json`.

The [full locale replay](locale-table-replay.json) uses the unmodified pinned
Go generator, official CLDR 32 core archive, the IANA registry dated 11 May
2023, and 255 synthetic country-code links generated from those CC0 labels.
All bytes of both `tables.go` and `common.go` match the pinned module after
offline regeneration. Substituting the March 2021 registry changes the table.
The CLDR archive's exact Unicode licence already appears in the distributed
notices. The local source package carries both pinned upstream inputs and
offline instructions. The historical Root Zone page is absent from this replay.

The archive attaches the full selected terms to the verified module members
and carries the same app notices and SBOM. The renderer bytes remain
unchanged.

## MathJax webfonts in the source reference

The [webfont ledger](mathjax-webfont-origins.json) binds all 23 CommonHTML
webfonts to their exact blobs in the pinned MathJax 3.2.2 source and both
copies in the locked npm package. The [scoped notice](mathjax-webfonts--OFL-1.1.txt)
preserves the SIL Open Font License, copyright and reserved names recorded
in 21 unchanged font files. Both Vector files match the original MathJax
Consortium [2017 revision](https://github.com/mathjax/MathJax/commit/5cf6a8980214beabb41d0f13d1b543c8d754c900).
Their separate history and metadata identify them with the accompanying
MathJax Apache licence.

The D2 source package includes these upstream files as reference copies for
the build inputs. The current D2 renderer uses MathJax's SVG path and
the source archive check covers the CommonHTML files. The same two upstream
archives occur in the published D2 revisions 2 and 3. A companion notice can
accompany those historical downloads after separate publication approval.

## Pygments material retained through Chroma

[Chroma's import history](https://github.com/alecthomas/chroma/commit/d12529ae612a5d63d38a92e28accfe91d66bf2bf)
records the Pygments style import. Chroma v2.14.0 retains the converter tools
and embeds 240 lexer XML files and 64 style XML files. Every one of those
files occurs verbatim in the current D2 browser WebAssembly and in both
native renderer archive slices. The [compressed input index](chroma-embedded-inputs.json.gz)
records each source digest and its byte offsets in these artifacts.

The [scoped receipt](chroma-pygments-origin.json) records three complete
token-to-style matches with Pygments 2.2.0 under Chroma's conversion rules:
Monokai (27 entries), Paraíso Dark (35) and Paraíso Light (35). The
Paraíso templates credit Jan T. Sott and Chris Kempson’s Base16 Builder. Chroma's
`regexp.go` also repeats 267 bytes of the Pygments lexer development guide
after comment and whitespace normalization. These comparisons establish the
lineage of the matched styles and excerpt. The embedded input index records
Chroma’s complete XML footprint separately.

The distributed notices and D2 source package include the original
[Pygments BSD terms](https://github.com/pygments/pygments/blob/f442d0e155a062c4a851cfb344056d8abbf8d865/LICENSE)
and [author credits](https://github.com/pygments/pygments/blob/f442d0e155a062c4a851cfb344056d8abbf8d865/AUTHORS).
The source package retains the exact Chroma 2.14.0 ZIP with its XML files,
tools and separate MIT notice. The corresponding-source preparer checks
the receipt against the browser and native renderer digests and the exact
Chroma source ZIP before including the Pygments notices.
