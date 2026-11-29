# Native D2 Quick Look build and source boundary

MostlyText's Quick Look worker links a controlled D2 Go archive for static,
offline SVG. The archive is not the published `@terrastruct/d2` browser bundle
and does not replace the Preview or Export renderer. The worker owns the
three-second process deadline and preserves an escaped-source snapshot before
the compiler runs. A failed or slow compile cannot edit the selected file.

## Exact inputs

- D2 source: `d2lang/d2` commit
  `581c91096b62d644fb5168313142c836b7e68e74` (the same source used for
  MostlyText's controlled browser WebAssembly replacement).
- Go: official `go1.24.6.darwin-arm64.tar.gz`, SHA-256
  `4e29202c49573b953be7cc3500e1f8d9e66ddd12faa8cf0939a4951411e09a2a`.
  The arm64 host toolchain cross-compiles the x86_64 slice with Apple clang.
- Chroma v2.14.0 module ZIP: SHA-256
  `1fc346b3317079b8c8ab6927cd3f3da494561116f0e9613a08a714bd9cfbd76a`.
  The reviewed Liberation Mono 2.00.5 font patch is SHA-256
  `5c37b1b89796e190aa07ebe96642bf1b0d0743291d96e41ad7328b1c70285f7e`.
- Bridge: `bridge/main.go` SHA-256
  `e78352d6e06924a6d5decae3373df9a2dbad07b216202b7b46ac0bfe852b4869`;
  `bridge/go.mod` SHA-256
  `76b76fbac72a4a1b140b732a2de5b8ac1daf4013457c4cc862b4446fe232e3f2`;
  `bridge/go.sum` SHA-256
  `e2f7fa0917a01c1a4bfac57d7cb6c5dba118837e067898327f46be505b56cb02`.
  The module sums pin Go dependencies. Their root licence texts and remaining
  per-file questions are tracked in the D2 source-review packet and issue #14.

The exact native `go list -deps` closure contains 18 external Go modules. It
shares 15 with the historical browser source graph and adds
`github.com/dop251/goja`, `github.com/go-sourcemap/sourcemap` and
`github.com/google/pprof`; the historical browser graph separately includes
Go Brotli. `native-module-closure.json` records each module version, sum,
source ZIP digest and source-package disposition. The three new root licences
are copied into `compliance/licenses/`. Goja's retained floating-point
formatter also uses `ftoa/LICENSE_LUCENE` and
`ftoa/internal/fast/LICENSE_V8`, both copied verbatim. Only `pprof/profile`
appears in the linked Go package closure, so `pprof/third_party/svgpan` is not
claimed as retained; its source ZIP retains the separate licence. The
[combined local review package](source-package-2026-11-30.md) includes the native
closure and its three additional source ZIPs. It still needs independent
per-file and rights review before it can become an approved corresponding-source
offer for the new archive.

## Rebuild

From the repository root, supply the extracted official Go toolchain, an exact
D2 Git checkout and the verified offline module cache:

```sh
MacDown2/scripts/build-d2-native-quicklook.sh \
  /path/to/go1.24.6 \
  /path/to/d2-581c9109-git-checkout \
  /path/to/verified-go-module-cache \
  /tmp/D2NativeQuickLook.xcframework
```

The script archives the exact D2 commit, extracts the pinned Chroma ZIP,
applies the checked font patch and builds both macOS architectures with
`-mod=readonly -trimpath -buildvcs=false -buildmode=c-archive` and linker
flags `-s -w -buildid=`. Go's archive headers otherwise include timestamps.
It reconstructs a deterministic archive with Apple's `libtool -D`, combines
both slices and creates a SwiftPM binary target. It refuses an existing output
and uses no network during the build. The bridge's `main` is intentionally
empty; the only exported entry point is `MostlyTextD2Render`. Its returned
buffer belongs to C and must be freed by the Swift caller.

The current universal static archive is 66,803,320 bytes and SHA-256
`98300dac2cad67f107e871eef4836a7e7ceeff2c40aa57661afe53707e97b35c`.
The generated C header is SHA-256
`9b450c7ed42620703986ca3ef029e2358d1067722696184cf754b924a6d48153`.
The XCFramework `Info.plist` and module map are separately recorded in
`compliance/inventory.json`. Two complete offline runs of the checked recipe
produced identical XCFramework trees. Removing an extra trailing blank line
from the checked-in `go.mod` changed its source hash; a third offline build
still produced an identical XCFramework tree and archive. The earlier scratch prototype had
accidentally compiled a C test harness into its archive; the checked recipe
copies only `main.go`, `go.mod` and `go.sum`. Separate arm64 and x86_64
headless C harnesses returned the same 10,029-byte SVG for `a -> b` (SHA-256
`bbc2bf28bd2fae25ee5cd0f47ab2fee8acfd86fc9f29ddb5b36167dfc071dd02`).

## Limits and unresolved review

The native bridge has no selected-file descriptor, URL loader or HTML publication
API. It accepts at most 65,536 UTF-8 source bytes and returns at most 2 MiB of
SVG. The parent kills and reaps the whole worker at its existing deadline;
the Go call itself is synchronous. The Swift adapter then checks the SVG root
and viewBox and passes the result through the existing passive sanitizer and
SVG identifier ownership validator. A compiler panic kills only the disposable
worker; the parent's source snapshot remains available.

The archive is linked into the service executable, so its Go runtime may
initialize in the XPC parent as well as the disposable child. The parent does
not call the D2 compiler, but complete cold-start, idle and Finder costs still
need installed-provider measurement. A local component run does not establish
that deadline or final signed-provider behavior.

This build record and local package do not complete issue #14's corresponding-source review,
font Reserved Font Name judgement, source publication authorization, anonymous
download receipt or final signed-artifact checks. The final version-matched
source offer must bind this native archive and the exact signed worker before a
release.
