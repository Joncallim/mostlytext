# Scoped Mermaid source replacements

The normal Preview, Export and Quick Look paths continue to load the same local
bundle and harness from their existing resource locations. The base is the
pinned Mermaid 11.17.2 npm bundle. Replace only the confirmed borrowed
RandomSeed copies, the Rough.js control-point flatness helper, the Cytoscape
corner and HSL channel conversions, the Gantt section helper, js-yaml's
error subclass, js-yaml's merge, key and ordered-map functions (from js-yaml 4.3.3; see
[the refresh record](../mermaid-js-yaml-lodash-refresh/README.md)), Khroma's HSL/RGB channel conversions, and Mermaid's DOM entity decoder.
The app bundle excludes the unused Cytoscape affinity method and replaces its optional WebGL shape distance functions. The original maps
describe the historical npm artifact. Separate exact span records bind
unchanged historical code to the resulting distribution.

The RandomSeed replacements use the multiplicative congruential method with
the MINSTD multiplier 48271 and the prime modulus 2147483647. All nonzero
supported integer states remain bounded and products fit in JavaScript's
exact integer range. Layout can move with a different deterministic random
stream. It keeps authored labels, nodes and edges. See the parameter
definitions in the [C++ random engine specification](https://eel.is/c++draft/rand.predef).

The cubic flatness measure uses the convex-hull property of Bézier curves.
The straight endpoint chord can be degree-elevated into a cubic. Compare
the Euclidean residual of both interior controls against that chord's
controls. The curve difference is a convex combination of those residuals.
The input tolerance remains a squared distance with the same factor of nine
as the former threshold. Axis-dependent subdivision choices may change.
The destination polygon endpoints, stroke and authored source stay intact.

The rounded-corner implementation constructs a circle tangent to two
finite segments. Its center lies on their angle bisector, the tangent points
are capped to half each segment, and the canvas sweep follows the turn.
It has an explicit sharp fallback for overlapping, straight or reversing
segments. Both caller modes and the existing prepared-corner object shape
are preserved. The old calculator, vector inversion and mutable scratch
state are removed. The new math uses segment geometry and the standard
canvas arc contract.

Tests check deterministic RNG state, curve bounds, endpoint handling,
radii, sweeps, tangent position and degenerate corners. Native rendering
and offline/package checks remain applicable on the exact changed bundle.
The bundled runtime and integrity record must be updated together. The
patcher is strictly offline and refuses unknown starting bytes, unrelated
regions or changed output.

## KaTeX settings and macro scope

The [KaTeX backport](katex.md) applies the upstream own-property checks for
GHSA-238p-pmpm-9mq7 to the existing 0.16.47 module. Its two source ranges,
attribution and negative and positive controls are recorded separately.

## Verification and retained spring code

The patched production harness rendered flowchart, hand-drawn flowchart,
mindmap, architecture and sequence fixtures in headless Chromium. The test
required authored labels, finite SVG paths, positive dimensions and PNG output;
all fixtures passed on the pinned base and replacement. The harness was served
on loopback only and made no external requests. The hand-drawn case made 24
observed calls to the replacement flatness helper in a separate instrumented
run. The standalone measures exercise the other helpers directly. A separate
review compared 129,600 rounded corners across both calling modes with the
historical calculation. Direction and angular placement matched, with a
maximum absolute geometry difference of approximately 1.05e-8. Exact native
and signed-artifact verification has its own evidence requirement.

The [spring comparison](spring-reference.json) covers the complete retained
factory and 256 outer source-map positions. After recording the var/let and
unconditional while/for differences, the current preferred factory and the
historical Velocity and Cytoscape factories have identical normalized bodies.
The installed notices include the Cytoscape Consortium, Koen Bok and
Julian Shapiro MIT texts. The [Framer source comparison](../framer-mit-reference/reference.json)
and [earlier releases](../cytoscape-borrowed-attribution/README.md)
record a historical BSD-style text for comparison. Those releases are
not established as the source used for this adaptation. The comparison
does not establish a unique historical copying event or clear every
other embedded Mermaid helper.


## Venn label wrapping

The shipped `@upsetjs/venn.js` 2.0.0 wrapper cites Mike Bostock's
[D3 issue example](https://github.com/d3/d3/issues/1642). Its word stack,
measured tentative line, overflow rollback and `tspan` creation follow the
standalone example, with Venn-specific width and centring. The
[example's latest gist revision](https://gist.github.com/mbostock/7555321/1b17baa35f75336a8d9f4c8292b1d1ab850f3d86)
declares GPL-3.0. The earliest captured gist revision has no `.block`
licence metadata. The exact grant of the historical adaptation was unresolved.

The [replacement](venn-wrap.js) keeps a single temporary SVG measurement
span. It finds the breaks by advancing over forward token ranges, then
writes the final spans and their offsets. It preserves the caller's measured
width, fallback radius, line balance and text-only insertion. The Venn
package and separately attributed optimizer notices stay in the inventory.

The [replay receipt](venn-wrap-replay.json) binds 185 source-map positions
to original bundle bytes `[3460856, 3461511)`. The two emitted functions produced
equal text, line breaks and coordinates in 6,048 real SVG comparisons,
including 5,271 multi-line labels. The production harness matched SVG and
PNG hashes on three loopback Venn fixtures. A separate instrumented replay
observed the replacement binding in all three.

## Natural curves

The [mapped natural-curve function](natural-spline-replay.json) from D3
Shape 3.2.0 ties 192 positions to original bundle bytes `[693422, 693818)`.
It cites Lubos Brieda's [spline article](https://www.particleincell.com/2012/bezier-splines/).
The original accompanying JavaScript uses the same control-point system,
row coefficients and forward and reverse solve. Its header permits use of
the algorithm and requests attribution. The scope of that statement for
redistribution of the adapted expression was unresolved.

The [new function](natural-spline.js) solves for second derivatives at the
knots using the symmetric natural cubic system. It sets the two outer
curvatures to zero, obtains the endpoint slopes on each interval, and
converts the slopes into Bézier controls. The D3 caller, two-point line
handling and surrounding source remain unchanged. The D3 Shape notice stays
in the distribution for its retained code.

The direct comparison checked 296,970 control coordinates from 2,944 knot
sequences. The maximum absolute difference was `5.46e-12` over the tested
range. The controls also check zero endpoint curvature and first- and
second-derivative continuity across joins. Three fixed-randomness browser
fixtures that request natural flowchart curves produced matching SVG and PNG
hashes. A separate instrumented replay confirmed the replacement ran in all
three fixtures.

## Rectangle boundary intersections

The [historical map and replay receipt](rectangle-replay.json) identify two
retained implementations that cite the same [2012 rectangle derivation](https://math.stackexchange.com/questions/108113/find-edge-between-two-boxes).
Mermaid's `intersect-rect.js` accounts for 77 mappings in original bundle
bytes `[795370, 795556)`. The Dagre-d3-es 7.0.14 layout utility accounts for
83 mappings in `[1109969, 1110239)`. Both old bodies follow the answer's
axis-selection inequality and signed coordinate branches. The map remains
evidence for the original distribution.

The [new source](rectangle.js) computes the ray parameter for reaching each
axis-aligned boundary. It picks the earlier exit, then writes the boundary
coordinate exactly and interpolates the other coordinate along the ray. The
two production splices preserve the respective entry points. Mermaid still
returns the right boundary for a coincident point and the centre for a
vertical ray on a collapsed-width rectangle. Dagre keeps its original
coincident-point error and returns a finite endpoint for the collapsed-width
vertical case. The existing Dagre-d3 and Graphics Gems line-intersection
notices still cover their respective retained code.

The exact generated functions were compared on 18,225 inputs each. Finite
predecessor positions agree within `2.85e-14`; 360 degenerate Dagre inputs
that previously produced a nonfinite coordinate now produce a finite hit.
The production browser harness rendered all six loopback fixtures with
matching SVG and PNG hashes after fixing browser randomness for the paired
comparison. An earlier byte comparison caught different random class-diagram
stroke control points; the PNG and shape endpoints already matched. Native
Preview and Export acceptance remains separate.

## Gantt section attribution remedy

The pinned outer map traces 48 emitted positions to lines 888–899 in
`src/diagrams/gantt/ganttRenderer.js`. Its adjoining comment credits
[Stack Overflow question 1890203](https://stackoverflow.com/questions/1890203/unique-for-arrays-in-javascript).
The question and its 2009 answer contain the same object-key accumulator
pattern and its Firefox comment. The exact imported revision and permissions
are undetermined.

The replacement uses a Set to select the first appearance of each section label
in the renderer's dense array of strings. It preserves the original ordering,
empty labels, case sensitivity and existing treatment of the literal
`__proto__` label. The source change is limited to the one emitted function
at byte range `[2721887, 2722027)` of the original pinned npm bundle. The
surrounding call site and generated name marker are unchanged. The original
source map remains historical evidence. The previous resource is rejected by
the new splice verifier with `Mermaid replacement differs: gantt_unique_sections`.

The production HTML harness rendered plain, interleaved repeated-section, and
Unicode/inherited-name Gantt fixtures before and after the splice in isolated
headless Chromium. For all three pairs the section labels and their order,
geometry, complete SVG SHA-256 and PNG SHA-256 match. All requests stayed on
loopback. The JavaScript controls also cover empty inputs, empty labels and
prototype-named labels. An installed signed-app acceptance check remains
separate.

## Cytoscape HSL conversion

Cytoscape 3.34.0 credits Michael Jackson for its HSL channel calculation.
His [published reference](https://gist.github.com/mjackson/5311256) uses the
same hue helper, channel calculation and rounding. The pinned map associates
42 emitted positions with lines 377–384 of `dist/cytoscape.esm.mjs` and 62
with its calculation at lines 418–426. No explicit grant was established for
this fragment.

The replacement implements the color wheel described in [CSS Color 4](https://www.w3.org/TR/2026/CRD-css-color-4-20261123/#hsl-to-rgb)
using a clipped linear ramp. The formula computes the darkest value and color
spread from saturation and lightness. Each channel samples the ramp with its
own phase. The two splices cover original bundle byte ranges `[1336143,
1336266)` and `[1336515, 1336688)`. The surrounding parser still handles hue
wrapping, accepted input syntax, saturation/lightness bounds, and alpha. The
old unfilled/undefined return for rejected inputs and old grayscale behavior
on hue overflow are preserved.

A differential run called the production parser extracted from the previous
and patched resources on 3,707,561 accepted inputs. Alpha matched throughout.
There were 2,568 inputs with at least one one-unit channel difference. Every
changed channel was within 2.85e-13 of a half-integer before 8-bit rounding in
both implementations. Twenty-one additional controls covered wheel boundaries,
achromatic colors, alpha boundaries, hue wrapping, invalid input and integer
overflow. A standalone test checks the replacement against representative
channel values. The previous Gantt-only resource failed scoped verification
at `hsl_channel_helper`, and regeneration from the pinned npm bundle produced
the checked-in resource exactly.

## js-yaml error construction

The [2015 js-yaml change](https://github.com/nodeca/js-yaml/commit/acb734f8daf9ce8094b3f48d0b8d92b832a42153)
added [Stack Overflow question 8458984](https://stackoverflow.com/questions/8458984) as a citation
alongside the two constructor and stack-trace calls, comments, and
`util.inherits` pattern used by the answer. The version in Mermaid is [js-yaml
4.3.0](https://github.com/nodeca/js-yaml/blob/33d05b5d29a8c21360f620f7e1c1706e24522eda/lib/exception.js).
Its source file has 128 outer mapped positions. Four are at the first retained
call on line 26 and six are at the second retained call on line 36. The exact
import and the later edits warranted replacing the constructor and prototype
assembly. The existing js-yaml mark, snippet and message formatter is kept.

The replacement uses the built-in Error subclass constructor. Its public
fields, enumerable message, name, length-two constructor, Error inheritance,
full and compact `toString`, and engine-generated stack are preserved. The
first real harness check found native stack headers lacked the formatted
message when the first implementation provided it only after construction.
The replacement now passes the complete message to the native constructor.
The pre-splice runtime fails the new verifier at `yaml_exception`. The splice
covers original npm bundle bytes `[941782, 942173)`.

The production harness in headless Chromium rendered valid YAML front matter
and reported two malformed inputs, an unclosed flow sequence and duplicate
mapping keys. The valid document's complete SVG and PNG matched the pre-splice
resource. The two diagnostics matched their pre-splice reasons, marks, error
names, compact and detailed messages, constructor behavior and presence of
the diagnostic call stack. The test allowed only loopback traffic.

## Khroma HSL and RGB channels

Khroma 2.1.0 contains a second copy of the color conversion credited to
[Michael Jackson](https://gist.github.com/mjackson/5311256/132d6d1f39bf422e03c8ab86b5329d6f4dfbc383).
The exact mapped source is `dist/utils/channel.js` (SHA-256
`6a4c576f50c8bfc211550291865f159c21dee1745b94a14542ec0f39c2d47146`).
Lines 38–50, 51–64 and 65–86 account for 34, 78 and 105 positions in
the replaced range. The cited gist revision did not establish an explicit
grant for the three retained routines. This range is independent of the
earlier Cytoscape replacement.

The [replacement](khroma-channel.js) samples a clipped ramp around the
[CSS HSL color wheel](https://www.w3.org/TR/2026/CRD-css-color-4-20261123/#hsl-to-rgb).
It derives the gamut spread from lightness and saturation. In the reverse
direction, peak channel and cyclic neighbor indices identify the hue sector.
The two directions retain Khroma's normalized input, lazy per-channel query,
achromatic behavior and return scales. The existing clipping, parser, user
syntax, serializers and opacity behavior are outside the splice. The spare
`hue2rgb` property had no callers outside the replaced block. The exact
original range is `[16090, 16849)`; its SHA-256 is
`6d8b7898a1a815fcd864265781cb6fcfe7d53aa0056c4b3309ddf47fc226e57c`.

The comparison covered 7,518,653 grid and boundary channel queries and
29,106 additional fractional RGB queries close to white or black. Every
RGB-to-HSL result matched bit-for-bit. HSL-to-RGB differs by at most
2.85e-13. Rounding to integers differed in 1,546 cases where both values
were within 1.14e-13 of a half-unit threshold. The first raw
negative-infinity hue was outside the normalized helper domain. The public
parser applies remainder before querying channels. The first browser probe
also exposed that the existing front-matter path rejects authored negative
hues. Both spellings are included as rejection controls.

Review found two fractional saturation errors in earlier versions of the
replacement. One calculation lost precision near the black and white
boundaries. A second changed the output for very close RGB components.
The finished code retains the original unit-scale inputs and operation
order for saturation. The four focused fractional controls and the larger
fractional comparison pass with the current resource.

The [offline comparison](khroma-offline-render.json) ran the production
harness in headless Chromium on eleven fixtures under each of two palettes.
It matched the vector and raster results, dimensions and rejected-input
diagnostics with zero external requests. The fixtures include an HSL
half-channel tie and two authored fractional RGB values close to white.
Babel, Webpack, Jison and nested Cytoscape proofs were replayed against the
current resource. They keep historical npm map coordinates.

The previous checked runtime was 3,574,695 bytes with SHA-256
`8f84923a3b6f3c5cd29b0cbe9bfa259f19acce4960b697ccbf1d8f5b3ae062d6`.
The Khroma checkpoint replay was 3,575,417 bytes with SHA-256
`d389136315b89444a8e524e8cd97e72fd67cf0095915746b4e202b27c7e17164`.
An installed signed-app acceptance check remains separate.

See [nested attribution review](nested-attribution.md) for the separately
retained WICG and Dagre-d3 source and notice scope.

## Mermaid DOM entity decoder and retained Venn and front matter code

Mermaid's `src/utils.ts` credits [entity-decode 2.0.1](https://github.com/shrpne/entity-decode/blob/9c47b5d889c1fc999f1961db0ccae0cde4799c6f/browser.js).
The distinctive escaping sequence and accompanying comment are also present
in the [earlier mattcasey answer](https://stackoverflow.com/a/13091266),
whose answer metadata identifies CC BY-SA 3.0. The [MIT Vue reference](https://github.com/vuejs/vue/blob/a855dd0564a657a73b7249469490d39817f27cf7/src/compiler/parser/entity-decoder.js)
has a simpler parser wrapper. Reproduction from the pinned npm bundle removes
the complete 168-byte emitted implementation at `[736599, 736767)`. The old
resource fails the exact splice verifier at `entity_decode`.

The replacement uses the browser's character-reference parser in a detached
textarea. It shields literal tag openers and preserves literal CR and NUL.
An entity-decoded percent sign remains text in front of digits or a Unicode
escape spelling. The former helper decoded those sequences a second time.
The 11,466 isolated comparisons differed in 168 such cases. Six direct
browser controls also passed with the exact replacement, including raw
closing markup, leading LF, CRLF, literal and numeric NUL, and percent.
No element children were created. The production harness passed five
paired Chromium fixtures with identical SVG, PNG and dimensions and no
external requests, including Venn and CRLF front matter. The first comparison
stopped on encoded-Unicode label expectations in the old direct render path.
The paired fixtures use literal Unicode. The encoded-label outcome remains
outside the passing comparison. A separate signed WebKit run remains pending. The renderer harness calls `mermaid.render` and
the entity-decoder call is in `mermaid.run`. The separate DOM-path test showed
the expected percent correction with actual SVG output on both builds.

Mermaid's front matter delimiter explicitly credits [Jekyll's Ruby regular
expression](https://github.com/jekyll/jekyll/blob/6dd3cc21c40b98054851846425af06c64f9fb466/lib/jekyll/document.rb#L10).
Its JavaScript adaptation changes the anchors, captures indentation and
accounts for CRLF. Three historical mapped positions identify the retained
expression. Include the full pinned Jekyll MIT text and Tom Preston-Werner
notice.

The exact published `@upsetjs/venn.js` 2.0.0 bundle matches the Mermaid
source map input. Ten functions match the parsed syntax of [fmin
0.0.4](https://registry.npmjs.org/fmin/-/fmin-0.0.4.tgz) after applying the
[Venn build's pinned patch](https://github.com/upsetjs/venn.js/blob/350c835aab4a92a7570963c28f725cf9f6e5f258/.yarn/patches/fmin-npm-0.0.4-e439f499bd.patch)
to the Nelder-Mead input and excluding raw spellings and source positions.
The 1,138 historical mapped positions identify unchanged compiled bodies in
the new resource. Include the pinned fmin BSD-3-Clause text and Ben
Frederickson notice. The [retained origins receipt](retained-origins.json)
binds original and shipped byte ranges, browser results and source identity
to the 3,575,771-byte result. These records address the named contributions.

## Cytoscape affinity propagation

The [clustering origin receipts](../mermaid-generated-runtime/cytoscape/clustering-origins.json)
identify 589 mapped positions for the directly corresponding scratch arrays,
matrix updates, convergence and exemplar assignment. The notices
preserve the author of the original integration. The separately cited Juha
Karjalainen source lacks a verified grant for that retained code.

MostlyText's Mermaid dependency invokes Cytoscape for the CoSE-Bilkent
Mindmap layout and the fCoSE Architecture layout. The publisher inputs
import the core library for these two paths and select the named layout
extensions directly. The application HTML and native rendering bridge
expose the Mermaid renderer. They have no application API for Cytoscape
collection clustering. The affinity-specific identifiers have no uses
outside their declaration and initialization ranges in the shipped asset.
Keep the collection mixin slot with an empty object so the surrounding
bootstrap and the neighbouring algorithms remain byte-for-byte intact.

The [removal receipt](affinity-removal.json) records exact original ranges
`[1330393, 1330425)` and `[1385405, 1388464)` and the installed resource's
new identity. The previous bundle fails the pinned splice check. Confirm
that the affinity alias is gone and that the empty registry entry is pinned
by the integrity test.

Chromium compared four paired fixtures through the production harness.
Dagre, Mindmap and two Architecture fixtures retain the same SVG, PNG and
dimensions. The comparison controlled randomness and the clock to make
the generated SVG identifiers repeatable. A separate instrumented pass
confirmed both named Cytoscape layouts executed where expected. Both passes
made zero external requests. The first flowchart fixture configured
CoSE-Bilkent without a required root node and failed on the baseline.
The first Architecture byte comparison found four time-seeded Iconify
identifiers with identical PNG and dimensions. Those initial results
remain separate from the final comparisons. Protected signed WebKit
acceptance still requires the exact packaged resource.

## Cytoscape WebGL shape distances

The original Cytoscape build cites Iñigo Quílez for four GLSL shape
functions. The complete strings occupy publisher range `[1713888, 1714931)`.
The four neighbouring variable declarations and the rest of the renderer
stay intact. Preserve the earlier source links as historical evidence.

The new circle computes radial distance. The box projects a point into
the nearest rectangle in one quadrant and measures inside clearance
separately. The rounded box chooses its quadrant radius and measures
against the inset rectangle. The ellipse derives the closest point using
the normal equation described in [David Eberly's geometric analysis](https://www.geometrictools.com/Documentation/DistancePointEllipseEllipsoid.pdf)
(2020 revision, CC BY 4.0). The GLSL source implements its own shifted
parameter, separate singular-axis case and positive root bracket. A
geometric midpoint tightens wide positive brackets before switching to
arithmetic bisection. A direct circle path and an explicit line-segment
case handle equal and degenerate axes. The code includes no paper text
or pseudocode.

The [shape receipt](webgl-shape-distances.json) records 16,732 fragment
results read back from a floating-point WebGL 2 framebuffer. The
independent ellipse oracle searches the actual boundary by angle. The
largest absolute error across the four shapes is under 0.000009. The
first arithmetic-only attempt missed a near-axis ellipse case by 0.1245.
That point passed after the bracket changed. The prior ellipse shader
returned 53 non-finite values on the same matrix, including degenerate
axes. The circle, box and rounded box match the oracle within the same
tolerance before and after.

Four paired offline Chromium fixtures in the production harness produced
identical SVG, PNG and dimensions. The exact app assets opened only 2D
canvas contexts. A separate instrumented control enabled the optional
WebGL setting at its two private constructors. This compiled both
screen and picking shaders for the new source while preserving the same
paired output. No external requests occurred. Signed WebKit acceptance
remains an exact-artifact requirement.

## Dagre feedback-arc queue

The predecessor module cites [Cormen and coauthors, section 10.2](https://www.cs.mcgill.ca/~akroit/math/compsci/Cormen%20Introduction%20to%20Algorithms.pdf#page=261).
Its four sentinel-insertion pointer updates and two unlink updates occur
in the same order as the book's pseudocode. The publisher source map
contains 148 positions for the 609-byte predecessor module retained in
the previous asset.

The [replacement](dagre-feedback-queue.js) preserves insertion order
with an ordered set and uses a weak map to find an entry's current
bucket. Moving an entry removes it from its former bucket and appends
it to the destination. Dequeue removes the first remaining entry.
The persistent iterator is advanced only when the set contains an
entry, so a drained bucket can receive more work. The greedy algorithm
and its caller are unchanged. The pinned splice removes the complete
old queue module, including the unlink code.

The [comparison](dagre-feedback-queue-review.json) matched 50,000
queue operations, including moves between buckets and repeated
drain/refill. The unchanged production resource harness produced
matching SVG and PNG bytes and dimensions on seven fixtures. Seven
more pairs took the greedy branch using only test instrumentation.
No external requests were made. The first unseeded SVG mismatch also
reproduced with identical predecessor assets due to random curve
control points in class diagrams. The comparisons fixed the
browser random sequence without changing the shipped resource.
The exact signed-app checks remain pending.
