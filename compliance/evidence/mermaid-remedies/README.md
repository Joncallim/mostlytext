# Scoped Mermaid source replacements

The normal Preview, Export and Quick Look paths continue to load the same local
bundle and harness from their existing resource locations. The base is the
pinned Mermaid 11.17.2 npm bundle. Replace only the confirmed borrowed
RandomSeed copies, the Rough.js control-point flatness helper and the
Cytoscape corner construction. Keep the original maps as evidence about the
historical npm artifact. Separate exact span records bind unchanged historical
code to the resulting distribution.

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
The installed notices retain the Velocity MIT and Cytoscape MIT grants and both
the Framer MIT reference and older BSD-style comparison texts. These support
retaining this identified factory. The comparison does not establish a unique
historical copying event or clear every other embedded Mermaid helper.
