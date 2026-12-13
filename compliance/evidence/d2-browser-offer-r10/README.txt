MostlyText 1.0.0 D2 corresponding source, revision 10

Revision 10 adds the preferred source for the D2 browser WebAssembly
rebuilt on Go 1.27.5. Every revision 9 member is kept byte for byte, and
the revision 9 notes follow below. The native Quick Look library is not
rebuilt in this revision: its preferred source and recipe remain the
revision 9 Go 1.24.6 ones.

The browser module d2-browser.js is unchanged. The new d2.wasm has
SHA-256 bdcdf8ceb9026ca0530fcc958848723e001710f42fbbce846bd4716c8a01974e
(23,318,462 bytes). It differs from the revision 9 module in four ways:

  - Go 1.27.5 in place of Go 1.24.6;
  - newer brotli (v1.3.0), goldmark (v1.8.7), x/image (v0.49.0),
    x/net (v0.65.0) and x/text (v0.45.0), in patches/go-mod.patch;
  - Lodash 4.18.1 module bodies inside D2's Dagre script, in
    patches/dagre-lodash.patch;
  - a compress/flate log2 routine replaced in the Go SDK copy, in
    patches/go-flate-log2.patch. Go's comment cites a Stack Overflow
    answer for the old routine; the replacement calls math.Log2.

Go 1.27's compress/flate is Klaus Post's port of his own
github.com/klauspost/compress/flate, contributed to Go. His BSD-3-Clause
notice is in licences/d2-browser-go-klauspost-flate--BSD-3-Clause.txt.
The Unicode 17.0.0 data now selected by the browser build is covered by
licences/d2-go-unicode-bidi-java--Unicode-3.0.txt, already included.
The other new licence texts are under licences/d2-browser-*.

New members

  preferred-source/go1.27.5-mostlytext.tar.gz
      The go1.27.5 tag of https://github.com/golang/go (commit
      f5502b774a978526436e7e00b1ddcdd37467d183). Every source file in
      the golang.org/toolchain v0.0.1-go1.27.5.linux-amd64 ZIP used for
      the build is identical to the tag's file. The revision 9 edits are
      carried forward: the mgcscavenge prose replacement, the size-class
      generator paraphrase (the generator moved to runtime/_mkmalloc),
      Go's own IEEE CRC32 fallback on amd64 (Go 1.27's added AVX-512
      path goes with the routine it extends), and the omission of the
      race objects, BoringCrypto objects, Linux kernel excerpt and opaque
      testdata executables. Go 1.27 adds two race objects and three
      testdata executables, which are omitted the same way. The token.go
      change above is applied. evidence/d2-browser-offer-r10/go-source.json
      lists every edit and omission with its hashes.
  preferred-source/mostlytext-d2-browser-source.tar.gz
      The revision 9 D2 source with go-mod.patch and dagre-lodash.patch
      applied and dagre.js.br recompressed from the new dagre.js.
  preferred-source/go-module-proxy-r10/
      The five changed modules as published on proxy.golang.org, in
      module-proxy layout. Their hashes match the patched go.sum.
  preferred-source/browser-replay.json
      The hashes the browser replay checks.
  evidence/d2-browser-go-1.27/, evidence/d2-browser-go-1.27-origins/,
  evidence/d2-dagre-lodash-4.18.1/, evidence/d2-browser-offer-r10/
      Build receipts, the standard-library ledger and notices review,
      the origin review of new Go 1.27 code, the Lodash refresh, and
      fixture comparisons. All 31 fixtures render identically in ELK,
      Dagre and both sketch modes.

Browser replay on Linux

 1. Prepare the revision 9 browser inputs as its notes below say: seed
    the module proxy, populate MODULE_CACHE and create the patched
    chroma-v2.14.0 sibling. Unpack
    preferred-source/mostlytext-d2-browser-source.tar.gz with its
    leading directory removed into a new d2-source directory beside it.
 2. Add the five changed modules to the same cache:

      cp -R preferred-source/go-module-proxy-r10/. MODULE_CACHE/cache/download/

    The build checks them against go.sum. Generate the country-code
    table as the revision 9 notes say and install it at
    golang.org/x/text@v0.45.0/internal/language/tables.go. The x/text
    v0.45.0 table is byte-identical to v0.22.0, so the projection
    leaves the published file unchanged.
 3. Fetch golang.org/toolchain@v0.0.1-go1.27.5.linux-amd64 from
    proxy.golang.org (or use any official Go 1.27.5 distribution) and
    make a disposable SDK copy with the five preferred-source files:

      python3 build/install_d2_go_sdk_files.py GO_1_27_5_ROOT \
        preferred-source/go1.27.5-mostlytext.tar.gz \
        preferred-source/browser-replay.json GO_ROOT

    Only token.go changes the WebAssembly bytes; the other four files
    are prose or amd64-only code.
 4. Build:

      sh build/build-wasm-linux.sh GO_ROOT MODULE_CACHE /ABSOLUTE/d2-source OUTPUT.wasm

    The result is bdcdf8ceb9026ca0530fcc958848723e001710f42fbbce846bd4716c8a01974e.

build/prepare_d2_browser_offer.py reassembles this archive from the
revision 9 archive, a clean go1.27.5 checkout, the five module
downloads and the recompressed dagre.js.br.

-------------------------------------------------------------------------
