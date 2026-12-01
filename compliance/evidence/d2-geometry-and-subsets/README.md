# D2 curve geometry and SVG font subsets

This change replaces an undocumented code grant in D2's curve-intersection
helper and removes the Adobe reserved name from new SVG font subsets.
Preview, export and Quick Look continue to use the same D2 version and
the existing browser/native bridge. The patch has no new dependency.

The baseline is main `e93452767e991ea8c680aab02310592c8eecac04`, which
bundles D2 source `581c91096b62d644fb5168313142c836b7e68e74` with the
existing Chroma, default-font and ELK overlays. Those inputs and
historical build records are retained.

## Design and test boundary

- **Curve evaluation.** Use the de Casteljau recurrence to interpolate
  adjacent control points. For a cubic and a line segment, project the
  controls onto the line's unit normal. The derivative of that scalar
  cubic divides the parameter interval into monotone pieces. Bisect
  each sign-changing piece and test the boundaries for tangent or
  endpoint contacts. Filter by projection along the finite segment.
  This uses ordinary curve evaluation, quadratic extrema and bisection.
  It carries no translated Cardano solver, JavaScript demo sentinels,
  custom sorting routine or Graphics Gems evaluator. The source change
  remains inside D2's existing `lib/geo` API. A coincident curve has no
  isolated crossing.
- **Font subsets.** Use the existing font renamer on the remaining
  three Adobe TrueType sources. Preserve all glyphs, metrics, layout,
  original author credits and OFL fields. Continue to use the
  publisher's original full-font fallback encodings on a subsetting
  failure. The renderer's CSS aliases and exported text remain stable.
  The changed TrueType source files are scoped to the D2 font registry.
- **Failure behavior.** The patch tool checks source, scope and hashes
  before writing. Both runtime builds use the same five-file overlay.
  The earlier source and attribution history remains recorded in the
  source package. Verification uses the selected renderer bytes,
  browser-worker and architecture-native fixture runs and the existing
  hosted WebKit path. Private signed acceptance stays a downstream
  gate.

The two readable Go files, font zip and manifest carry the five exact replacements.
The three face files can be recreated by applying the existing
[`rename.py`](../d2-font-name-remedy/rename.py) function to pinned TTFs
with the same FontTools wheel. Use `--subset-inputs` on a disposable
D2 source tree during patch regeneration. Keep the older font overlay
and the matching ELK overlay in the normal browser/native rebuild.
Apply the five-file overlay last, using
`python3 compliance/tools/apply_d2_geometry_and_subsets.py D2_SOURCE`.

Focused curve tests cover three intersections, tangent, endpoint and
vertical contacts, finite-segment exclusion, reversed and zero-length
segments, and coincident/parallel geometry. The original code failed
four of nine initial cases. Independent review added diagonal collinearity.
The corrected replacement passes all ten cases. The integrated
comparisons include a rounded-node path and a separate font fixture.

The sibling `lib/svg/path.go` code expressed a cited Stack Overflow route
as expanded coefficients. Its replacement clips the original curve at the
end, then clips the remaining curve at the scaled start. A focused test
samples six intervals at five fractions each against the original curve.
Both historical paths remain identifiable in the source and earlier build
records. The [defined code receipt](code-bodies.json) binds the current
functions in browser and native code and rejects the old solver symbols.

## Renderer comparison

The [runtime receipt](runtime-receipt.json) binds the exact browser loader,
browser WebAssembly and two native slices including the unchanged ELK
worker and adapter. The [render receipt](render-result.json) records ten
browser diagrams and nine linked renders per architecture, using only
synthetic files. Browser compile results matched across runs. SVG bytes
matched after replacing only embedded font strings with fixed markers.
Both native builds retained the malformed-input status and empty output.
No drawing, network, owner files or application launch are required for
these comparisons. The final installed app and export viewer remain
release acceptance.

The font fixture previously exported a 41-glyph subset named
`SourceCodePro-Regular`. All three current outputs emit the same four
renamed subsets with their original copyright and OFL metadata. Full
original fallback data remain pinned where the subsetting operation fails.
The archive verifier confirms that the three new input files are present
and their original TrueType data are absent from all three compiled
products. The original approved fallbacks are distinct inputs.

Rebuild the current browser WASM by passing `runtime-receipt.json` as
the fifth argument to the [offline Go recipe](../d2-elk-replacement/build-wasm.sh).
The native build script applies the same source overlays automatically.
Copy `geometry_test.go` and `path_test.go` into the upstream `lib/geo`
and `lib/svg` trees under unique `*_test.go` names to replay the focused
Go tests. Use `verify.py WASM UNIVERSAL_ARCHIVE` to recheck the reported
code bodies and compare the result with `code-bodies.json`.
