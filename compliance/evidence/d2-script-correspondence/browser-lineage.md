# Source of the active D2 browser loader

The current 794,221-byte loader can be replayed from the original D2 npm
browser script, one reviewed historical MostlyText file and the two ELK
JavaScript inputs in the public revision 7 source offer. The result matches
the whole shipping file byte for byte. The original npm package SHA-256, each
intermediate identity and the final hash are in [the receipt](browser-lineage.json).

1. Apply the exact MostlyText export change to the browser script from
   [D2 0.1.33 on npm](https://registry.npmjs.org/@terrastruct/d2/-/d2-0.1.33.tgz).
   Exclude the unique embedded WebAssembly literal from both that script
   and the font-replacement predecessor. The other 867,031 bytes match.
2. Replay the reviewed split of that predecessor. The historical script
   verifies the Brotli literal and its decoded WebAssembly before replacing
   it with a fetch of the adjacent resource.
3. Repack the two files from the verified public package with the existing
   ELK tool. Its source edits replace only the two compressed literals and
   the ELK availability guard.

The [Brotli decoder](../d2-js-brotli-source/README.md) and
[Go JavaScript runtime](../d2-go-js-runtime-review/README.md) comparisons
were made against the split predecessor. The exact replay accounts for all
differences from that predecessor. Both decoder copies and the Go runtime
source string therefore carry forward unchanged in the current loader.
See the [public source replay](../source-offers/revision-7-publication.md#fresh-replay-from-the-public-source-package)
for the separate rebuild of the current WebAssembly, native slices and bridge.

## Replay

Use Node 26.11.1 and Python 3.11 or later. Download the original
[npm archive](https://registry.npmjs.org/@terrastruct/d2/-/d2-0.1.33.tgz),
the [font-replacement predecessor](https://raw.githubusercontent.com/Joncallim/mostlytext/2f349bd6e28dd50b6921cadd41945912d6466768/MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources/d2-browser.js)
and the D2 archive from the
[public revision 7 source offer](https://mostlytext.app/opensource/1.0.0/r7/).
The verifier hashes the original inputs before use and imports no
JavaScript from the uploaded source artifacts into the process.

```sh
python3 compliance/tools/verify_d2_browser_lineage.py \
  D2_NPM_TARBALL PRE_SPLIT_BROWSER_JS D2_R7_SOURCE_TARBALL > browser-lineage.json
cmp compliance/evidence/d2-script-correspondence/browser-lineage.json browser-lineage.json
```

This establishes distribution lineage from the official npm output. The
historical npm emitter execution and every nested Go and Dagre obligation
have separate reviews.
