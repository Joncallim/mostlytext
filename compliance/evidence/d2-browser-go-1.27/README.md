# D2 browser WebAssembly on Go 1.27.5

The browser renderer `d2.wasm` is rebuilt from the published revision 9 D2
source with Go 1.27.5 and current releases of the five modules that Go 1.24.6
era advisories applied to. `d2-browser.js` and the native Quick Look archive
(`libd2.a`) are unchanged; the native build still uses Go 1.24.6 and the old
module versions, and its rebuild needs Apple clang on a Mac.

| | Before | After |
|---|---|---|
| Go | go1.24.6 | go1.27.5 |
| github.com/andybalholm/brotli | v1.2.0 | v1.3.0 |
| github.com/yuin/goldmark | v1.7.4 | v1.8.7 |
| golang.org/x/image | v0.20.0 | v0.49.0 |
| golang.org/x/net | v0.35.0 | v0.65.0 |
| golang.org/x/text | v0.22.0 | v0.45.0 |
| d2.wasm SHA-256 | b863e8f6… | 35cfcf35… |

## Files

- `successor.json`: the receipt. Source, toolchain and module digests, the
  build recipe, the new module's structure, the fixture comparison and the
  Go source selection summary.
- `go-mod.patch`: the only source change, to `go.mod` and `go.sum`.
- `build-wasm-linux.sh`: the Linux form of
  `d2-elk-replacement/build-wasm.sh` (same offline environment and flags).
- `browser-render.json`: SVG hashes for the 31 fixtures in ELK, Dagre and
  sketch modes from the new module.
- `compare-browser.cjs`, `normalise-woff.py`: the comparison runner and the
  WOFF decoder used to compare old and new output.
- `go-stdlib-wasm.tsv`, `stdlib-ledger.py`: the 1,150 Go standard-library
  files the compiler selects for `GOOS=js GOARCH=wasm ./d2js`.
- `go-stdlib-notices.json`: notices captured from those files by
  `compliance/tools/prepare_d2_browser_go_notices.py`, which writes
  `compliance/licenses/d2-browser--GO-STDLIB-SUPPLEMENTAL.txt`.
- `errno.json`: the retained Native Client error-table function in the new
  module. `syscall/tables_js.go` is byte-identical to Go 1.24.6, so the
  review in `d2-script-correspondence/go-browser-errno-origin.json` carries
  forward.

## Reproduce

1. Prepare the revision 9 browser inputs as its `README.txt` says: seed the
   module proxy, unpack `d2-source`, add the patched `chroma-v2.14.0` sibling
   and install the country-code table projection.
2. With Go 1.24.6 and `build-wasm-linux.sh`, the shipped Go 1.24.6 module
   (`b863e8f6…`) is reproduced byte for byte. This checks the inputs.
3. Apply `go-mod.patch` in `d2-source`, download the new module versions from
   proxy.golang.org into the module cache (digests in `successor.json`), and
   fetch `golang.org/toolchain@v0.0.1-go1.27.5.linux-amd64`.
4. `build-wasm-linux.sh GO_ROOT MODULE_CACHE d2-source OUT.wasm` gives
   `35cfcf35b2aa0b2ef3fe16f8cddb1edf4b9a305c3921e54770f1e93c60d2464d`.

## Fixture result

The old module reproduces the recorded
`d2-script-correspondence/render-result.json` hashes for all 93 renders. The
new module compiles all 31 fixtures to identical JSON in every mode with no
errors. Its SVGs differ only inside embedded WOFF fonts, whose tables are
zlib-compressed: Go 1.27 rewrote `compress/flate`, so the compressed bytes
change. After decoding the fonts, all 93 SVGs are identical.

## Not covered here

- The native Quick Look archive, its fixtures, the signed app and the
  Quick Look time-limit tests.
- A source-offer revision for this build. Revision 9 matches the Go 1.24.6
  browser build; the inventory keeps a release-blocking open item until a new
  revision with `go-mod.patch`, the new module sources and a redone x/text
  country-code projection for v0.45.0 is published.
- An exhaustive per-file rights review of the 192 standard-library files that
  Go 1.27.5 adds to the selection. The notice capture found one new
  third-party notice (generated fiat-crypto code in
  `crypto/internal/fips140/nistec/p256_ordinv.go`), now reproduced.
  The outside-origin review of the added and changed files followed in
  `../d2-browser-go-1.27-origins/`.
