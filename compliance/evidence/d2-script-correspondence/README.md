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
and native payload identities. The remaining compiled Go and Graphviz
source/notice reviews, anonymous retrieval and signed acceptance stay open.

The three current Go build selections contain the same 1,355 standard-library
files as the preceding audited graph. [The current source ledger](go-stdlib-current.tsv)
records the bytes and per-target membership. 1,354 of those files exactly
match the official Go 1.24.6 source release. The remaining generated version
file is preserved and pinned from the SDK. Existing Sun, Cephes, Fiat Crypto
and Plan 9 notices remain applicable. Additional scoped credits bind Go’s
P-224 reference to the original ecGFp5 MIT grant and the match-skipping
source to Google’s Snappy BSD licence. Mathematical and socket-behavior
references in the standard library were reviewed as such. The source
selection is conservative and can include code removed by optimization.
