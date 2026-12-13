# Outside-origin review of the Go 1.27.5 browser build

## Owner summary

Moving the browser renderer `d2.wasm` to Go 1.27.5 brought in standard-library
code that the Go 1.24.6 review never saw. This review checked every compiled
file that Go 1.27.5 adds or changes for code that came from outside the Go
project, to the revision 9 standard. It found three things:

- **Klaus Post's compression code.** Go 1.27 replaced its Deflate encoder with
  a cleaned version of `github.com/klauspost/compress/flate`, contributed by
  Klaus Post himself ([Go commit 388145c](https://github.com/golang/go/commit/388145c51b0781594327b2646894dfaaaaaac0c6)).
  The Go files carry only the Go Authors header, while the klauspost/compress
  licence also credits Klaus Post. The notices now include that licence,
  scoped to the 14 compiled `compress/flate` files the port wrote or changed
  (`d2-browser-go-klauspost-flate`). This is precautionary: he contributed
  the code to Go under Go's contributor terms.
- **A Stack Overflow routine.** `mFastLog2` in `compress/flate/token.go` is a
  seven-line log2 approximation cited to a Stack Overflow answer (CC BY-SA).
  It is replaced, as D2's own matching Stack Overflow routine was in revision
  9: the browser build now uses a Go SDK copy whose routine returns
  `math.Log2`. Only the block-type estimate changes, and every fixture renders
  to byte-identical SVG.
- **Unicode 17 data.** Go 1.27.5 and x/text v0.45.0 use Unicode 17.0.0 tables,
  which are published under the Unicode License v3. The Unicode data notice
  now carries that licence beside the Unicode 15 terms.

The native Quick Look archive still uses Go 1.24.6 and is unchanged.

| | Before | After |
|---|---|---|
| `go/src/compress/flate/token.go` | `19c2dabd…` (official) | `43a18957…` (`go-flate-log2.patch`) |
| `d2.wasm` SHA-256 | `5ecaa32d…` (23,319,017 bytes) | `bdcdf8ce…` (23,318,462 bytes) |

## Files

- `origins.json`: the review. The port commit, a per-file comparison with Go
  1.24.6 and klauspost/compress v1.20.5, the Stack Overflow disposition, the
  Unicode 17 tables, items carried forward (wyhash, fiat-crypto, the
  scavenger prose) and the screening results.
- `go-flate-log2.patch`: the one Go SDK file change.
- `prepare-sdk.sh`: copies an official Go 1.27.5 SDK and applies the patch,
  checking the file before and after.
- `successor.json`: the build receipt, module structure and fixture result.
- `errno.json`: the retained Native Client error-table function, unchanged.

## Reproduce

1. Prepare the Lodash 4.18.1 browser inputs exactly as
   `../d2-dagre-lodash-4.18.1/README.md` says. With the official SDK,
   `build-wasm-linux.sh` gives the shipped predecessor `5ecaa32d…`.
2. `prepare-sdk.sh GO_ROOT SDK_COPY`, where `GO_ROOT` is the official
   `golang.org/toolchain@v0.0.1-go1.27.5.linux-amd64` SDK.
3. `../d2-browser-go-1.27/build-wasm-linux.sh SDK_COPY MODULE_CACHE d2-source OUT.wasm`
   gives `bdcdf8ceb9026ca0530fcc958848723e001710f42fbbce846bd4716c8a01974e`
   (two identical builds).

## Fixture result

`../d2-browser-go-1.27/compare-browser.cjs` compiled and rendered the 31
fixtures with the old and new modules in ELK, Dagre, sketch-ELK and
sketch-Dagre modes. All 124 compiled diagrams and SVGs are byte-identical,
with no errors.

## Still open

- `crypto/internal/fips140/aes/gcm/ghash.go` has a new constant-time multiply
  that cites BearSSL's description of the technique. Go writes it as loops;
  BearSSL's MIT source has not been compared yet.
- The source-offer revision for this build. The inventory open item lists
  what it must add, now including `go-flate-log2.patch`.
