# D2 for Finder on Apple silicon and Intel

The Finder preview now uses the same reviewed D2 source and Go 1.27.5 inputs
as the editor. This replaces the older Go runtime and the old Lodash modules
in the native Dagre layout. The previous source and receipts stay available
for comparison. No network access, file access or extra entitlement is added
to the renderer. The bridge still receives only the supplied bytes and the
worker retains its existing time, input and output limits.

## Build and source

The baseline is MostlyText 62c69050dd493f8ec6f4012e509239d9aa6877e2.
Use the combined revision 11 macOS replay script for a fresh reconstruction.
It prepares a private SDK copy, the local module cache, the reviewed Chroma
font patch and the preferred D2 source. The native recipe is
`build-d2-native-quicklook-r11.sh GO_ROOT D2_SOURCE_ARCHIVE MODULE_CACHE OUTPUT_XCFRAMEWORK`.
The paths, sizes and digests in `native-replay.json` identify this build.
Run on Apple silicon with Xcode 26.6 (17F113), targeting macOS 26.

Both builds use D2 581c91096b62d644fb5168313142c836b7e68e74 and the
revision 10 browser source overlay including Dagre's Lodash 4.18.1 changes.
The native bridge imports 18 external modules in addition to D2. The bridge
code itself is unchanged. The Go version, Goldmark, x/image, x/net and x/text
changed. The browser's Go Brotli module is absent from the native graph.
The five local replacements are D2, Chroma, Goja, go-colorful and
csscolorparser. Go's Intel IEEE CRC32 fallback and the Go Deflate log2 change
are included in the source projection. All five reviewed SDK files and
the projected country-code table are checked before compilation.

The earlier library was 62,228,664 bytes. The current universal library is
60,536,128 bytes. The initial compile and an independent clean-build-directory
replay matched both architecture hashes, the generated C header and the
universal archive. The release process must still check the signed worker.

## Attribution

`stdlib.tsv` is the union of the two native builds' Go standard-library
selections. For each architecture, use the recipe's bridge environment and
`go list -mod=readonly -deps -json .` before compilation. For every standard
package collect GoFiles, CgoFiles, SFiles, HFiles, CFiles, EmbedFiles and
SysoFiles relative to the SDK root. Sort by path and record the architectures,
byte length and SHA-256. The 1,406 paths include the SDK-generated
`src/internal/runtime/sys/zversion.go`. Other official inputs match the
Go 1.27.5 Git tree before applying the documented SDK changes.

The supplemental notice includes the root licence and patent grant, distinct
Go copyright lines, the identified Sun, Cephes and generated notices, plus
the selected source headers for the Intel memory copy, exponential routine
and the public-domain reference credit. The four selected vendor licence
roots match the Go root licence. The existing module and assembly credits,
Klaus Post, Unicode 17 and the precautionary BearSSL credit apply alongside
this record. A compressed header estimate cites an answer for a numeric
constant and a socket comment cites a discussion of OS behavior. Neither
contains an attributed snippet in the selected source. This source-selection
review does not assert that every source file survived linking.

## Direct bridge comparison

Run `python3 compare-native.py OLD.xcframework NEW.xcframework OUTPUT.json`
with Rosetta available for the Intel control. Each case launches a fresh
headless executable. The 31 shared fixtures plus a basic diagram, a code
block, malformed input and oversized input give 35 cases on each of the
two architectures for each library. Empty input is one of the 31 fixtures.

The first harness incorrectly expected success for empty input. The unchanged
bridge rejected it with code 2, as its contract requires. Once corrected,
raw cross-version comparison first differed at math-01. The difference was
in a compressed WOFF data URL. The final comparison retains every raw hash,
requires raw equality across architectures at each revision and compares all
other SVG bytes, font headers, ordered table names, checksums and decompressed
table bytes across revisions. It rejects unknown WOFF metadata. The archive
includes the comparison program and `render.json`.

All 32 successful SVGs per run matched after decoding the embedded fonts
(43 fonts per run). Empty and oversized inputs returned 2 and invalid syntax
returned 5 without output. Elapsed times include process startup and, for
Intel, Rosetta translation. They do not measure Finder, cold registration,
signed extension loading or the production worker's deadline.
