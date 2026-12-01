# D2 font and text runtime origins

The original font subsetting, font conversion and text measurement credits
accompany the D2 browser renderer and both Quick Look worker architectures.
These are three scoped code origins inside D2 at
[`581c9109`](https://github.com/d2lang/d2/tree/581c91096b62d644fb5168313142c836b7e68e74).

| D2 source | Primary reference and retained correspondence | Distributed text |
| --- | --- | --- |
| `lib/font/subsetFont.go` | [gofpdf v1.16.2 `utf8fontfile.go`](https://github.com/jung-kurt/gofpdf/blob/a2a0e7f8a28b2eabe1a32097f0071a0f715a8102/utf8fontfile.go). The explicit D2 credit, original author and grant, whole helpers including `fileReader.Read` and `generateTableDescriptions`, and the larger adapted `GenerateCutFont` route match. | [Arteom Korotkiy's complete per-file ISC notice](../../licenses/d2--GOFPDF-FONT-SUBSETTING-NOTICE.txt) |
| `lib/font/font.go` | [Fontello `ttf2woff.js`](https://github.com/fontello/ttf2woff/blob/1cfdbe6bb2cef1a0c168c209f664d5d1ce1322e2/ttf2woff.js). D2 identifies the JavaScript port. It keeps the same sorted table traversal, skipped head checksum, recomputed SFNT adjustment and compression fallback. D2 substitutes Go binary and zlib calls and omits external WOFF metadata support. | [Vitaly Puzrin's complete MIT notice](../../licenses/d2--FONTELLO-TTF2WOFF-LICENSE.txt) |
| `lib/textmeasure/textmeasure.go` | [Pixel v0.10.0 `text/text.go`](https://github.com/faiface/pixel/blob/fd73dd5216fc15d19d39df97838f107f6a28ce04/text/text.go). The explicit D2 port carries the control-character ruler and buffered-glyph traversal, including UTF-8 recovery, previous-rune and advance state. D2 substitutes its font registry and measures bounds without drawing. | [Michal Štrba's complete MIT notice](../../licenses/d2--FAIFACE-PIXEL-LICENSE.txt) |

The comparison snapshots have SHA-256 `b443f4bd74ce3f9e093b0d3c19e2efbce84ab79f1c07627fd4c69088bfc24830`
(gofpdf), `c64f4aacbd618bec8cc46d73623832e0ccacc7fc06708067696ef8c04e417f1d`
(Fontello) and `7ca4a320232d1ace0305b2064e11b516cb2d38d489ee3d26cec9b466d422f303`
(Pixel). These are accessible matching references. D2's own source names the
projects without pinning the historical copying checkout.

Two other retained adaptations already have matching distributed texts. D2's
[`lib/log/levelhandler.go`](https://github.com/d2lang/d2/blob/581c91096b62d644fb5168313142c836b7e68e74/lib/log/levelhandler.go)
credits the [Go slog example](https://github.com/golang/go/blob/go1.24.6/src/log/slog/example_level_handler_test.go).
The wrapper, flattening in the constructor and delegation correspond.
D2's [private SVG formatter helpers](https://github.com/d2lang/d2/blob/581c91096b62d644fb5168313142c836b7e68e74/d2renderers/d2svg/code.go)
credit [Chroma's pinned formatter](https://github.com/alecthomas/chroma/blob/v2.14.0/formatters/svg/svg.go).
The entity escaper, category fallback and style iteration remain recognizable.
The distributed Go and Chroma notices cover these scoped adaptations.

[The runtime receipt](result.json) binds the exact D2 source files and the
shipped browser WebAssembly and native archive. It uses Go's PC and
WebAssembly element tables to reach a defined body in the browser, and
defined local text symbols in each Mach-O slice. The executable proof is
for the selected symbols. It does not use a plain binary text search or
assert emission of every source line.

## Runtime issues found on the predecessor

The same proof finds `lib/geo.ComputeIntersections` in all three outputs.
D2 describes that source as a manual port of [Particle In Cell's cubic
intersection code](https://www.particleincell.com/2013/cubic-line-intersection/),
including the article comments. The article in turn cites Stephen Schmitt's
cubic-root implementation. No grant was established for that combined code.
This is a retained implementation gap. D2's general MPL notice does not
supply the missing grants. The neighbouring curve evaluator was introduced
with the [Gonum dependency removal](https://github.com/d2lang/d2/commit/6b595ba8c7b9bd03cd765ffccf320cff1464e5b5)
and explicitly cites Robert D. Miller's Graphics Gems method.

The subset path also produces a modified Source Code Pro Regular WOFF from
an original input face that was eligible for retention in the application.
The original copyright and OFL metadata survive. The subset still has the
Adobe reserved name. The previous five-face rename targeted changed full
input faces and did not cover this emitted subset. See the
[SIL distinction between web-font subsetting and embedded document fonts](https://openfontlicense.org/webfonts-and-reserved-font-names/).
Since the SVG stores extractable font bytes in CSS, the conservative
replacement is to use distinct subset names and retain the original OFL
and author information. The matching full original fallbacks can keep their
original names.

## Unicode data credited in the Go build

Go 1.24.6's [Unicode tables](https://github.com/golang/go/blob/go1.24.6/src/unicode/tables.go)
name Unicode 15.0.0. The pinned
[x/text v0.22.0 normalization and case tables](https://github.com/golang/text/tree/v0.22.0/unicode/norm)
use Unicode 15.0.0, while its
[language tables](https://github.com/golang/text/blob/v0.22.0/internal/language/tables.go)
name CLDR 32. The selected [uniseg v0.4.7 generated tables](https://github.com/rivo/uniseg/blob/03509a98a092b522b2ff0de13e53513d18b3b837/graphemeproperties.go)
cite and use Unicode 15.0.0 files. The app carries the original complete
2022 Unicode data terms from the contemporaneous ICU release and the exact
CLDR 32 text. The latter also matches the existing CLDR 32.0.1 license
used for ELK. These are conservative data notices for the selected Go source
graph. They do not assert that the linker retains every generated table.
[2022 Unicode data terms](https://github.com/unicode-org/icu/blob/ff3514f257ea10afe7e710e9f946f68d256704b1/icu4c/LICENSE)
· [CLDR 32 terms](https://github.com/unicode-org/cldr/blob/5dfac9269ed58eeaeddd6ca887bdc7eb43a481fd/unicode-license.txt)

## Replay

Run `python3 compliance/evidence/d2-runtime-origins/verify.py SOURCE_TARBALL WASM UNIVERSAL_ARCHIVE NOTICE`
with the recorded four inputs, then compare the JSON to `result.json`.
In the unpacked source-review package the notice files are under `licences/`.
The package readback also binds the recorded
D2 source members and the exact gofpdf credit.
