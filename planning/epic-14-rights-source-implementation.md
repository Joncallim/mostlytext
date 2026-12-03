# Issue 14 rights and source remediation

## Owner summary

MostlyText bundles several diagram engines and their nested code. This pass makes their attribution and source packages match the code actually shipped. It keeps the renderers offline and retains the current dependency versions except for the narrowly rebuilt D2 payload needed to replace the embedded font. Historical evidence remains intact. Unresolved permissions, publication, the signed candidate, and legal interpretation stay explicit release gates.

## Baseline and reconciliation

The implementation baseline is `07f9f6d1277d17aff1699116cada35c8eb7ef09d` on 14 November 2026. Ordinary compliance passes; strict compliance has six findings: two planned source locations and four aggregate independent-review entries. The 70 MiB D2 archive at `d2-source-review-bundle.tar.gz` passes its pinned verifier, but it omits identified ELK and JavaScript Brotli coverage and predates the proposed font replacement. The 58-member Graphviz archive with SHA-256 `e9db382f36e79f5153c1c31a32700084327ea735fb51dd811293116d648923ca` is historical; current assembler output differs, so a newly named package is required. The D2 notice calls the minified browser file readable corresponding source; that overstates what it contains.

The issue's checked technical parser classifications remain intact. None grants third-party permissions. Source-offer status remains `planned` until separately authorized public publication and anonymous retrieval. The Apple account agreement and binary signing are outside this pass.

## User journeys and invariants

- A user can render Mermaid, D2, and Graphviz locally in preview and export without a network dependency.
- A recipient can read the bundled notices and, after separately authorized publication, obtain a version-matched preferred-source package for each required offer.
- If provenance or permission cannot be established, the release gate remains open with an exact question; no checker exception or silent omission converts uncertainty into a pass.
- Preserve old receipts and shipped-version correspondence. New D2 bytes require a new controlled build record and affected rendering checks. Notice-only changes do not alter renderer resources.

## Ownership and data flow

`compliance/inventory.json` is the canonical component graph. `compliance/licenses/` holds complete selected texts. `compliance/tools/compliance.py` generates the notices and SBOM included by the app. `compliance/evidence/` records source-to-bundle correspondence and review limits. `compliance/tools/prepare_*_offer.py` builds local source packages from pinned input archives. The Swift renderer targets own the runtime resources; this pass does not change their public interfaces, concurrency or cancellation contracts.

Source inputs and hashes → scoped provenance and component records → generated notices/SBOM → deterministic local source archives → ordinary/strict compliance and app resource verification. The strict checker remains unchanged.

## Slices and stop conditions

1. Verify retained archives and capture each newly reported borrowed snippet against actual source/map bytes. Stop a claim if the cited reference does not match the retained code.
2. Add supported scoped notices and provenance for the Framer/Velocity, ELK, JavaScript Brotli, Go runtime, JamaJS and other confirmed nested contributions. Preserve unresolved grants as review entries.
3. Convert the official Liberation Mono 2.00.5 regular TTF without altering any sfnt table, patch only Chroma's embedded source, and build D2 with pinned Go inputs. Stop if conversion, source correspondence, or representative behavior cannot be demonstrated.
4. Review the finite Graphviz link-input union, direct objects and generated/runtime inputs. Include conservative applicable notices where exact retained-code proof is unavailable. Prepare new D2 and Graphviz archives with manifests, hashes and explicit limits.
5. Regenerate notices and SBOM, run the full compliance suite, ordinary and strict checks, affected renderer/export/offline checks, and have a separate reviewer inspect the integrated source coverage. Submit a PR and record immutable evidence on issue 14. Audit issues after each issue mutation.

## Failure, trust and performance model

All upstream archives and generated bundles are untrusted inputs to bounded offline verification. Packaging rejects unsafe paths and mismatched hashes. No upstream build/publish script is executed. The app remains offline. D2's controlled rebuild must compare compressed size and representative render latency with the existing payload; materially worse output is reported rather than silently shipped. A missing source revision, grant, or complete generated-code input remains an explicit open item. No application binary or source package is published by local preparation.

## Verification

Run `python3 -m unittest discover -s compliance/tests`, `python3 compliance/tools/compliance.py check`, and `python3 compliance/tools/compliance.py check --release`; inspect generated notices/SBOM and source archives, run focused renderer tests and a pinned Release app build for any resource change. Strict failures requiring public source, independent rights approval, or the exact signed artifact are expected until those gates are actually complete.


## Scoped Mermaid replacement amendment

The exact predecessor bundle remains the baseline for historical audits. The
installed resource replaces the identified Rough.js, layout-base and Cytoscape
fragments with the readable MostlyText implementations in
[the remedy record](../compliance/evidence/mermaid-remedies/README.md).
The rendering interface, local resource locations and all unrelated bytes stay
the same. Layout positions or hand-drawn paths can vary within the existing
diagram contract. The compliance check now enforces the exact replacements and
their presence in the artifact contract. All existing release and source-offer
predicates still apply.


### Dagre queue and KaTeX source offer

The retained Dagre feedback-arc queue uses the six cited textbook
pointer updates. Replace the private bucket implementation using an
ordered set and a weak map. Keep the greedy consumer, ordered queue
operations and bundle entry points. Verify the exact splice, normal
and forced greedy rendering, and unchanged mapped KaTeX ranges and
C4 shape bytes. These checks cover the replacement and the affected
source package, with installed Release and signed-artifact checks
recorded separately.

Verify the complete original Mermaid source map against its pin when
assembling the KaTeX source offer. The archive carries the exact
KaTeX entry identity and the already included preferred source and
module. It excludes the original map container because its other
entries include the historical renderer fragments that MostlyText
replaced. The embedded notice, inventory and source package use the same
revision 7 address. The assembler's first retry identified the older
revision 6 link in the runtime trailer.

## D2 default font name amendment

The licence review found five bundled Adobe-derived TrueType faces that retain
a Reserved Font Name and differ from the publisher reference. The D2 source
patch changes those names while preserving glyphs, metric tables, copyright
and licence metadata. Three corresponding fallback encodings change. The
publisher WOFF fallbacks and other faces are preserved. Both renderers use the
same patched source. The existing browser JavaScript, renderer interfaces and
offline operation stay intact. Bind the historical input, new builds and local
source archives separately. Installed WebKit, Quick Look and exact signed
app verification remain separate acceptance steps.

## Controlled ELK replacement amendment

The historical publisher build could not be reproduced with the pinned final
compiler and source ordering. Use a reproducible controlled build of ELK
0.8.1 with elkjs 0.8.2 and an adapter over the existing synchronous API.
Both architectures of the native archive and the browser Worker use the
same wrapped ELK source. WebAssembly needs a matching rebuild because it
also embeds the small setup source. Keep both output generations with their
original evidence. The browser keeps the same bundle route, decoder, Go JS
runtime and public preview/export API. Validate error recovery, output and
performance before integrating. Guide and exact artifact bindings are in the
[ELK replacement record](../compliance/evidence/d2-elk-replacement/README.md).

## Go test binary exclusion

At `ca03d6a007d42f8994fd8febbf79fa43aa74ce28`, the staged D2 preferred Go
source still carries a LibTIFF shared library used by Go's ELF parser tests.
The other recognized object fixtures are also outside the three D2 build
selections. The recipient needs source that can rebuild the shipped renderers.
Go's complete test corpus is available from its original distribution.

Extend the existing Go archive projection with the explicit, hash-bound list
of test-only binary members. Keep the test sources, build inputs, generated
SDK metadata and licences. Refuse a changed binary identity, a duplicate
exclusion or any overlap with the selected renderer source. Leave the
renderer, notice bundle, inventory and strict release rules intact. Rebuild
the unpublished archive and compare every retained member to the previous
packet, including each selected Go source and the renderer build receipts.
The historical public archive digests and fixtures remain evidence.

## Graphviz circuit solver amendment

The current `9df8022469755ef7d57b1a308059b782201c0c69` renderer still carries
Ken Turkowski's matrix solver. The original 1983 distribution identifies the
implementation. The permission record for that implementation is incomplete,
so the proposed revision 6 Graphviz archive stays held. Users should still
have the Neato circuit layout, both with ordinary edge lengths and with
weighted or disconnected graphs.

Keep the existing Graphviz 16.0.0 build and local rendering interface. Inside
Graphviz's Neato layout, replace the circuit matrix factorization with
Gauss–Jordan row reduction. The two callers already allocate and exclusively
own both working matrices. They use the inverse only after success and free
both arrays after failure. The solver may overwrite their contents while
keeping each row pointer fixed, which preserves Graphviz's array deallocation
contract and avoids allocating another matrix.

Use the same grounded conductance matrix and resistance-distance formula.
Keep the current failure return so the surrounding layout can select its
existing fallback. Check for invalid values, singular or non-finite pivots
and non-finite intermediate results. Preserve the final unused row and column
of the two scratch matrices. The output of a failed inversion is discarded
within the existing Neato call boundary.

The separate Kamada–Kawai entry point formerly used Graphviz's global node
sequence numbers to address a component-sized matrix. The layout scan already
assigns dense component-local indices. Use those indices and check both
endpoints before writing. Invalid resistance and conductance values return
through the existing fallback. Test the default stress layout against the
predecessor and require successful weighted circuit layout in Kamada–Kawai.

First qualify the numerical behavior against an exact fraction inverse,
including pivot swaps, singular matrices and weighted graph inputs. Compare
the previous and new renderer using fixed-seed circuit fixtures and independent
ordinary layouts. Rebuild with the pinned compiler, verify that the archived
sources and linked objects for the retired solver are absent, and regenerate
the linker/compiler receipts, notices, inventory and package. Verify
performance on the affected rendering path before integrating. Keep the
historical attribution in the review record. Publication still needs approval
of the exact new manifest and anonymous verification, and the exact signed app
still needs the protected acceptance checks.
