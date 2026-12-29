# Validated raw-body rendering and inline accessibility probe

Baseline main 7e8e5a26f72cc21de34e6cabc3522cf44a493f5b (PR87), tree
35c84202ff64349e76e97b7b26f2a7eacdfc5be2, matches qualified head
9c4b221c3f7522d81b58c4e9b73e0cf74b75d747. The actual inspection engine is
e394d7cf111a90b4393df7a18e989dfec0a28931 and Textual metadata is
2337a7751605ed819ed6ce71a450fe29608deb40. Complete PR87 CI passes 3,512 package
and 619 app tests plus all four locked builds. This next slice preserves one
accepted equation body through native rendering, with bounded cache retention.
It remains a prerequisite for joint production activation and native acceptance.

A validated body is an opaque immutable engine value that can only be obtained
from the actual parser's bounded body inspection. It stores original raw body
bytes and the explicit limits, never an escaping mutable atom tree. Validation
returns the same structured invalid/internal/resource outcomes as inspection,
plus a token on success. The existing inspection API remains source compatible.
The token equality/hash must compare exact UTF-8 bytes rather than Swift String
canonical equivalence. It is a renderer cache key component, not a source occurrence.

The engine adds Math.init(ValidatedBody) and typographicBounds(for:ValidatedBody,
...). Both layout and Canvas use one private render-input enum, separating legacy
auto-delimiter String input from validated raw-body input. Cache keys include that
mode and body limits, so cached automatic interpretation cannot bypass raw-body
parsing or limits. On a cold token render, rerun the actual bounded parser in body
mode (no delimiter detection). Cancelled/failed revalidation yields no glyphs and
must not publish a new valid result. Rendering is still font/UI work; bounded
parsing is not a hard graphics execution deadline. Existing legacy String API
remains usable and retains its automatic delimiter semantics.

Give AST and display caches explicit finite entry ceilings. These are safety
limits on retained entries, not a claim of exact byte accounting or whole-editor
performance. Cache misses recompute the same immutable semantics; eviction can
never discard authored source. Enforce identical mode/body/limit keys for both
primary and measured-width alias display entries. Keep font/style/proposed width
in display identity. Actual 100-equation benchmark must remain unchanged and pass.

Textual adds a backward-compatible typed attachment factory accepting the engine
ValidatedBody, the existing inline/display style and caller-owned occurrence UUID.
Only that validated overload accepts a caller-localized authored-source label and
localized action name. Existing .math(latex:...) factories/parser behavior remain
source compatible. A default-no-op environment action taking UUID allows a user
to activate the accessible equation without inventing a URL scheme. This is not
first-party source authorization: the eventual app callback must resolve the UUID
in its accepted current lifetime/generation/exact-source analysis, select its own
range, and clear secondary selections via existing E22 controls. Stale or absent
UUIDs do nothing. No authored URL can mint that UUID capability.

The attachment's SwiftUI view presents its authored label as an image/equation
and a named accessibility action. SourceAction is optional when no identity is
provided; no bogus action is exposed. Actual system VoiceOver is still a held
native criterion. Hosted native component tests must show the accessible wrapper
is built through the existing inline paragraph attachment path, preserve neighbors
(including scalar boundaries inside graphemes), sizing and source identity. Final
app accessibility tree and keyboard/source selection remain separate evidence.

No whole Markdown renderer replacement, second Export renderer, document source
rewrite, hosted service, product CLI/native local execution or signing-key use.
No first-party diagnostic string is hard-coded here: caller localizations will
enter catalogs with the joint production adapter. Font/resource/licence bytes and
unrelated third-party runtime sources remain unchanged. If the actual Textual
paragraph renderer drops the wrapper or source action, stop for a named focused
probe instead of claiming accessibility from an unattached SwiftUI value.

Qualify Foundation token semantics, exact cache mode identity and error behavior;
compile actual engine/Textual locally only; run real hosted typesetter/attachment
and full package/app/all4-build CI. Preserve original failures. Then jointly
activate Preview and Export against shared source-bound analysis, shared valid
body tokens/error semantics and physical worker budgets. Do not enable one path
while the other still strips comments/newlines or uses independent dollar grammar.

## Textual accessibility preimplementation finding

Actual Textual AttachmentView.swift resolves each attachment.body as a Canvas
symbol and draws it at Text.Layout run bounds. An accessibility label/action on
MathView alone cannot be assumed to survive that symbol rasterization. The next
slice needs a named actual hosted accessibility probe before choosing the final
presentation. Candidate options: native accessible per-occurrence overlays using
the already available run geometry, or an accessibility representation that
preserves ordinary paragraph/link reading order. Do not replace whole paragraph
accessibility or hide unrelated inline text/links. Do not claim that a labeled
Canvas symbol establishes an equation element. Native VoiceOver remains separate.

## Ready implementation boundary

The raw-body rendering slice may proceed independently of the accessibility
probe. Its immutable prerequisite interfaces are recorded in PR87 and engine
e394d7cf111a90b4393df7a18e989dfec0a28931/Textual2337a7751605ed819ed6ce71a450fe29608deb40.
Do not merge the dependent app slice before that prerequisite qualifies/merges.
This slice changes only engine validated-body/render-input/provider plumbing,
Textual's typed factory/body choice and matching dependency metadata, first-party
native component tests, and compliance/evidence. No app production adapter yet.
Accessibility factory data/actions remain excluded until the focused Canvas
probe chooses an effective representation. Keep that deferred scope explicit.

The public token has read-only source and limits and a non-public initializer;
only validateBody can produce it. BodyValidation repeats inspection outcomes,
carrying ValidatedBody only on success. validateBody performs one inspection;
rendering reparses on an AST cache miss with the same body mode and limits.
DisplayProvider uses RenderInput as the atom and display cache identity, including
both primary and measured-width alias keys. Legacy automatic input and raw body
are distinct, with exact UTF-8 hashing/equality. AST cache retains at most 512
entries; display cache at most 1,024 entries. Entry ceilings do not promise exact
resident-byte accounting or interrupt graphics operations already in progress.

Named native checks must compare typed attachment bounds with engine token
bounds; prove automatic versus raw-body cache isolation in both invocation orders;
retain authored source, comments and source UUID; cover repeated equal equations
with distinct occurrences; and keep the original real 100-equation renderer
budget unchanged. Existing String factory remains compatible. Foundation checks
exercise token factory failures, exact-byte identity and actual raw-body parser
semantics. Cache mutation remains inside the existing serial lock; no mutable AST
or display tree escapes the existing renderer boundary. Cancelled raw-body calls
must not return a cached display before observing ambient cancellation.

Completion requires exact owner patches/licence and unaffected-file hashes,
Foundation Debug/Release controls, actual target compilation, complete hosted
package/app tests and all four locked builds, verified merge and issue re-audit.
This cannot alone close shared grammar/parity, source diagnostics, accessibility,
navigation or final native acceptance. The next production unit must jointly
switch Preview and Export, including reference-link identity under rewriting.

### Cache implementation correction before qualification

NSCache.countLimit is advisory, not a hard entry ceiling (Apple documentation:
https://developer.apple.com/documentation/foundation/nscache/countlimit).
The initial unqualified candidate using countLimit is therefore rejected. Use a
small lock-owned dictionary cache that clears existing entries before admitting
a new distinct key at capacity. Updates to an existing key do not flush it.
This deterministic reset policy keeps retained entries within the stated limits
without a second lock or an unbounded key registry. It can lose cache warmth at
capacity; the unchanged real 100-equation benchmark must pass. A Foundation-only
cache control must show released values after capacity eviction, unchanged values
on replacement, exact-key separation and successful recomputation after eviction.

## Named accessibility preimplementation probe

A test-only PreviewTests window on the hosted runner compares a labeled standalone
instance of the actual native math attachment with that same labeled attachment
inside actual InlineText/Canvas paragraph rendering. A synthetic static-text
control and both ordinary paragraph neighbors must appear in the same-process
accessibility tree before any observation is considered valid. Record labels and
whether the inline equation label survives; neither possible answer alone is a
release pass or a test failure. This is a measured architecture question, not an
assertion that the baseline is accessible or inaccessible. Bound tree traversal
and asynchronous layout readiness, and close the owned synthetic window afterward. No local
execution is permitted; compile only locally, execute solely on hosted CI.
If positive controls fail, preserve the setup failure and do not infer an absence
or choose the accessibility design from an empty tree. No broader app/VoiceOver
acceptance follows from this component probe.

The readiness probe yields the main actor between bounded checks; it does not
spin a nested blocking RunLoop while SwiftUI state changes need that executor.
The original 50 checks at 10 ms stay unchanged before first hosted execution.

### Preserve memory-pressure eviction as well as the hard ceiling

The dictionary candidate's entry ceiling is correct but replaces the original
NSCache's automatic eviction under memory pressure. Preserve that existing
behavior. Use NSCache storage with a lock-owned admission upper bound, without
retaining a separate key registry. Before inserting a distinct absent key at the
ceiling, remove all cached objects and reset the bound; replacing a present key
does not spend another admission. Automatic eviction can only make the bound
conservative. A reference-owned helper keeps storage/counter together under
copies. No delegate mutates counters outside the existing renderer lock.

The first unqualified dictionary helper/tests and their passing logs are retained.
Cache-control tests now measure actual weakly retained objects after repeated
admission and check correctness for any returned hit; cache persistence is not a
contract when automatic eviction is allowed. All upstream/parser/token assertions
remain unchanged. The hard entry ceiling is separate from advisory countLimit;
no memory-pressure callback or key registry can grow without bound.

## First hosted accessibility result and focused diagnosis

The first full CI run 42034991725 at 2e61c096 fails one probe setup requirement:
all labels collected from NSWindow are empty, including every positive control.
All five validated-body native functions and the unchanged renderer performance
suite pass, but later app builds/tests do not run. Preserve this failure and infer
no inline accessibility result from it.

Apple exposes NSHostingView.accessibilityChildren and navigation-order children as
the SwiftUI accessibility entry points. Diagnose that actual hosting view directly,
including unignored children; record both hosting and window roots plus visibility,
key status, activation policy and child types. Match the existing owned native
mount fixture's makeKeyAndOrderFront and animationBehavior.none setup. Keep the
same controls, traversal limits and 50 x 10 ms readiness limit. This is a setup
hypothesis pending native observation, not a claimed fix or permission change.

Add an isolated hosted diagnostic workflow that copies the exact probe test into
an owned SwiftPM test-only package with the same three immutable dependency pins.
It uses macOS/Xcode 26 and no credentials beyond read-only checkout. Full existing
CI stays unchanged and remains the merge gate; the focused job cannot substitute
for package/app/four-build qualification. Preparation and post-resolution checks
must prove exact test bytes and matching lock revisions. Local preparation/compile
may run; local native execution stays held. Allowed additional files are the
focused workflow, its fixture preparer and evidence. This avoids repeated full
application builds while investigating a narrowly unknown native setup.

### Hosting-root diagnosis result and executable result gate

Focused run 42040496028 at c70cdbe1 prints activationPolicy=2 (prohibited), visible
window but windowIsKey=false, and no hosting/navigation children or positive
labels. Its test actually fails. The new workflow incorrectly reported success
because the tee pipeline lacked explicit pipefail; preserve that job status and
raw failing output together, never use the green status as qualification.

Make this owned test process a normal application while the probe runs, finish
its launch if needed and activate it; restore its previous activation policy at
teardown. This changes no system permission, account or protected application.
Keep all original controls/readiness/traversal bounds. Record activation/launch
state. This is the next measured setup hypothesis, not a proved accessibility fix.
The workflow now explicitly enables pipefail, and its always-run verifier also
requires the actual one-test passing summary and a true positive-control record.
A false/missing record or failed summary must fail independently of shell status.

## Self-process accessibility initialization candidate

The activation-policy correction f5ea16e1 still fails the focused native test
([42042051846](https://github.com/Joncallim/mostlytext/actions/runs/42042051846)).
The workflow now reports that failure correctly. Native virtual children are
empty despite direct public host queries. Before choosing another event-host
architecture, the next candidate makes a public AX role request to this test
process only, on a detached task while the main actor yields, with a 0.5-second
messaging timeout. It neither requests trust nor prompts nor changes permission
settings. Record the result and require the application role in addition to all
existing native positive controls, without changing polling/traversal bounds.
An AX failure or absent controls remains a failed setup, never absence evidence.
The earlier source/raw failure is preserved. This is an unqualified candidate
until fresh hosted execution; final VoiceOver acceptance remains separate.

## Fitted layout through attachment paint

The app’s selected equation body remains the authority for semantics and source
navigation. Preview now gives Textual’s paint symbol the original fitting width
and resolved font from the same attributed run that supplied its placeholder.
The fitted math view draws its selected geometry at the measured size. Textual
preserves the original attachment identity for selection and accessibility. It
retains the last valid container width across source and appearance changes.
Export similarly paints the intrinsic geometry it measured for allocation.

The earlier engine returned different geometry for the same width after another
document used a different width. Offscreen rendering through the actual Textual
builder and overlay changed 1,904 pixel-buffer bytes on returning from 44 to
37.5 points. With the engine cache repair the two buffers matched. A separate
44-point check on the same repaired engine still differed from the matching
fixed-proposal reference by 2,037 bytes when Textual used the old paint route.
The current fitted path matched the reference at 44 and 80 points. A reused
builder also matched each fresh render after a resize, font change and return to
its initial geometry.

These controls run on actual SwiftUI rasterization without opening the app.
The final pinned app still requires the protected multi-tab sample, narrow
wrapped equations, source actions, and Preview and Export comparison.

The first hosted Debug frame showed correct inline bases but stacked the
standalone display equation in a wide pane. The independent hosted baseline
painted that display on one line. A detached `NSHostingView` reproduced the
new failure without an application window. The 650-point pane first reported
an intrinsic coordinate-space width of zero, then 32 and 41 points. The
fitted display stayed 204 points high after resizing to 44 points and back.
A standalone display block now takes the available proposal and keeps the
configured alignment within it. The Preview keeps its leading alignment.
The same local resize sequence measured 28, 204 and 28 points after the
repair. The full-app case also checks the actual display image frame against
its inline counterpart before recording the two screenshots.

## Typed Unicode in an equation

[Build 9 lost typed letters and relation signs](https://github.com/Joncallim/mostlytext/issues/9#issuecomment-8184437686).
The renderer could accept a script after discarding its base. The resulting
image looked valid even though it described a different expression. The
failure reached Preview, Quick Look and published output. A successful
parse and a nonempty image are insufficient to prove text fidelity.

Follow the same typed-body path. Keep the source, delimiter handling,
UTF-16 offsets, limits, cancellation, colour and geometry owned by their
existing components. The [parser repair](https://github.com/Joncallim/swiftui-math/pull/2)
keeps a grapheme together. Single Greek variables and familiar relation
and operator signs enter their math classes. Other ordinary characters
can use the system font fallback. A caller that needs monochrome output
can reject unsupported colour glyphs before the rasterizer drops them.
The shared evaluation makes that request so the existing visible source
and warning are used for the affected equation only. No text is rewritten
on disk. Font coverage varies across machines. A change to a limit, cache
identity, admission of invisible syntax or loss of another authored
character requires a new review.

[Textual](https://github.com/Joncallim/textual/pull/4) and the direct app
and package dependencies select the same parser. Only the two manifests
in the Textual fork changed. Its bundled Prism payload, MIT text, layout
sources and attachment logic stayed identical. The parser fork retains
the same font files and notices. The attachment comparison still admits
only the recorded independent parser revision against its historical
baseline.

With the old package lock the two new app-package tests reported ten
failures. Inline and display images differed for equivalent raw and TeX
forms, a single capital disappeared, and a colour-only glyph passed
without a warning. Compare actual PNGs in the same process for each
supported pair. Also require painted pixels in the base of `日^2` and
check the diagnostic offset, fallback source and unchanged neighbouring
expressions when a glyph is unsupported. The two app-package tests
exercise a different boundary from the parser's 257 Debug and 257 Release
passes and Textual's five optimized attachment checks. The private
signed build still contains the old parser. Recheck both presentations,
Quick Look and exports on its signed successor.
