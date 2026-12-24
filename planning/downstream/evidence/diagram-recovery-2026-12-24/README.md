# Recover a failed diagram in Preview

## Owner summary

A reader should be able to try a timed-out diagram again without
editing the document, duplicating a tab or starting an export. Keep
the error visible and add the existing localised Retry action for a
timeout or an unavailable renderer. One activation asks the existing
renderer for one more result for that block. The editor, the other
diagrams and other windows keep their state. Large and malformed
input still gets the existing diagnostic. Do not automatically repeat
expensive work or extend a renderer's deadline.

## Evidence and scope

Baseline [main at 411216c0](https://github.com/Joncallim/mostlytext/commit/411216c05135fa01ac3517c6d3d6fe731b81de57).
This is a correction to the native Preview failure path in
[E20 §7.2 and §9](../../../epic-20-implementation.md) and
[E21](../../../epic-21-implementation.md). Keep the renderer,
localization, review and candidate rules of
[release hardening](../../../RELEASE_HARDENING.md).

On the [French first-run journey](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-8026290896)
on macOS 26.6.2, an original tab kept reporting a timeout after
another tab rendered the identical 801 bytes in the same process.
The first observation used ordinary local Release sources at 4137b5fd
in a disposable guest. The app block views in question are unchanged
from the baseline. The rendered document and French catalog content
match on the observed build. Keep the first failure. The tooltip
establishes a timeout, without distinguishing admission from script
execution. This is independent of the prolonged WebKit sessions in
[#15](https://github.com/Joncallim/mostlytext/issues/15).

| Input or observation | SHA-256 |
|---|---|
| French sample and copy | `a2ed6b8f51845961fca6fb52eedd97d68be8677a316454faada7bfdc432ae50d` |
| Initial diagram warning, unchanged at next capture | `85fd370dc8ed98babdea12f97835e76beec091ab8aa7acff60d82761f6420c0d` |
| Second tab with all three nodes | `c50a4e701adb64782bf6ced950d9b5594f6fac9de36f7df3a68bb53f090d1715` |
| Original tab showing the timeout detail | `3d0b0d28d23491fe5dc27eb9156a89c51e6f15dfd168d77af84021031e59b68e` |

A cache miss permits another call. Previously the view only requested
a result when its task started or its source or palette changed.
That leaves a failed block without an action even when WebKit is
ready. The three engine adapters have the same state transition.
Mermaid decodes its PNG for display. D2 and Graphviz use the existing
SVG (vector image) display path. Copy as SVG keeps the vector payload.

## State and boundaries

Keep this correction in the app's three diagram block views and their
shared presentation. Do not change inter-module imports or renderer
protocols. The view owns its loading, success and error states. The
existing renderer owns admission, execution, cancellation and caching.

1. A fresh block or a change in exact UTF-8 source or resolved render
   context starts with a clean view identity. A previous image, Copy
   action or retry capability cannot represent the new request.
2. On success, show the diagram. On the typed timeout or
   renderer-unavailable errors, retain the inline diagnostic, help text and a
   keyboard-accessible Retry. For syntax, typed source/output size
   errors, local image decode failures and unknown errors keep the diagnostic without a new request. Never treat
   user text as an action or translation key. The renderer-unavailable
   category also includes some deterministic engine refusals (e.g.
   pixel limits). Preserve that classification without promising that
   another attempt will succeed.
3. Accept a press only for the current failed attempt. Withdraw the
   button synchronously. Start the replacement using a SwiftUI task
   scoped to this block. Revalidate on completion. A second failure
   can offer another explicit choice. There is no background loop.
4. Editing, appearance changes and teardown can supersede a request.
   A cancelled worker cannot publish into a later view. The display
   never writes or reformats the source. No persistence, network,
   clipboard, export, pool-size, asset or timeout policy changes.

## Verification plan and stop conditions

* First mount the unmodified adapters with controlled renderers that
  report a timeout or unavailability, then succeed. Require the real
  action to be present and operable. Preserve the failing run. Also
  check syntax, limits, cancellation, a held result, source and context
  changes. Inspect the visible bounds of translated actions.
* Run the same Swift Testing selections after the app repair. Exercise
  the real shared engines, French sample and the existing catalog,
  preview, clipboard and failure controls. Use the locked resolution
  and [repository workflow](../../../../AGENTS.md). Recheck the
  combined branch with its renderer classification changes.
* In an isolated app, open the sample, observe the three-node graph
  and verify the original source. Rehearse recovery separately with
  a controlled failure. Preserve any failed first launch, even after
  a successful retry. Distinguish controls from ordinary app results.
* Stop for changed renderer authority, source loss, stale presentation,
  unbounded retries or any need to relax a limit. A recovery control
  does not by itself settle the cold startup cause, the complete
  non-English walkthrough, or signed release acceptance.

## Results on 24 December 2026

In the isolated macOS 26.6.2 (25G83) arm64 guest, the mounted
Release test first failed on the unchanged application at `a30b814d`.
All three adapters lacked an accessible Retry action. A controlled
renderer returned a typed failure before success. The test then
passed at `f077f2f0`, including the displayed image, call count
and unchanged context. The first broad selection passed 19
tests. The initial local test harness build needed two supporting
test files before it could execute.

Expanded tests identified two further defects. At `171d2ac8` a
held result survived a change between canonically equivalent spellings
in the isolated adapter (22 of 23 passed). This does not demonstrate
document loss. The outer Preview already distinguishes block bytes.
At `9e7a5025` the narrow action could shrink to 10 by 8 points.
The expanded test also needed a visible fixture type for its generated
extension and a conversion to screen coordinates for its bounds check.

At `ab7eea34` the adapter carries exact bytes before SwiftUI compares
inputs. Narrow views use a labelled symbol. **23 tests passed in seven
suites** including translated controls over 12 language/width pairs,
changing source and context, held work, removal, repeated failure,
syntax and size refusals, neighbouring diagrams, clipboard contents
and the three real renderers. Run these suites serially with Swift
Testing (`--no-parallel`).

```text
DiagramPreviewRecoveryTests
DiagramFailurePresentationTests
DiagramClipboardTests
MermaidPreviewIntegrationTests
D2PreviewIntegrationTests
GraphvizPreviewIntegrationTests
MixedDiagramRendererIntegrationTests
```

The guest used a temporary Release test entry point in a copy of the
app target with these tests compiled in. The ordinary locked Debug
build-for-testing also produced the real test bundles. The focused run
does not replace normal hosted tests. The application subtree at
`a2eb5737` is unchanged from the passing revision. The localization
inventory now points to the four moved lines. SwiftFormat, strict
SwiftLint on all six changed Swift files, both string audits and their
tests, renderer localization, catalog checks and both compliance
checks passed. Independent source and evidence review rechecked the
spelling and narrow layout repairs.

| Retained record | SHA-256 |
|---|---|
| Original failure log | `c2c66eb7897c8990c53106f225405eec491a58fdfe066f4c58ef56bf22e1ea8c` |
| Spelling failure log | `3128de3133eddf88ba5485cd557100d6cd3a29a8cb6c3f2871410f5457841200` |
| Narrow test log | `c3245af197c48e597316896ba5978561880f3a11df69708338f05dce75fa15a9` |
| Last mounted test executable | `e293cb36c0aed39c49f069d35997ebafdb77b0d1e6d56ec1e642a3ac5c484a5c` |
| Passing log | `09d5d2ea59c2fdaf782606d8beda4c633f9378fbd36f07033b434b9e19d913b7` |

### Ordinary app control

A separate local merge of `05c522e7` and `a2eb5737` produced tree
`10d57e194c4ab7171327cd0db0372b4d0fe38017`. The locked Release app
and command line tool built. Compiled catalog checks exercised 3,014
lookups (2,995 direct and 19 known Math fallbacks). A clean French
profile opened the same 801-byte sample in its first tab. All three
nodes appeared. Copy as SVG (the vector image) produced the expected
labels. In a second document D2 and Graphviz also rendered and copied
correctly. Malformed Mermaid showed its localized error without Retry.
A separate oversize Graphviz viewport produced the unavailable detail
and **Réessayer**. It still refused the oversized input after a click.
All three file inputs and the sample recovery text retained their
expected hashes. The mounted tests above establish the request counts
and eventual success on a recoverable failure.

| Ordinary ad hoc control | SHA-256 |
|---|---|
| Executable, updates off | `65037416f00a03586bf57229d7edfbe755d3bcfa2020d80fbced17a22b799f29` |
| Sample SVG | `c6d61f47f7a25c35b4553a7f584fac201f731cb044e23c3d6ffddb0820a27e32` |
| Mixed input, 164 bytes | `d5d1d5239aecf72da473a3e1b77b9ecedf99c59107c067d3b571f77d0e07a4ac` |
| D2 SVG | `df15a0cb69b642d293a18423e3d0d5c5134c4774cb08f977c71280958c452eb2` |
| Graphviz SVG | `0b768a76e22a69c374b9c2a5f84bd58ab1eae2d81e6b6ff6c9c56fe0851d94c2` |
| Graphviz refusal input, 93 bytes | `887243cdfccaabc7ed5fdd8cb1cf8fe41d59631665400f22fa6ac064b34f57f3` |

This leaves physical keyboard navigation, a retained menu invocation
after removal, the cause of the first timeout, full language review
and the exact signed candidate outside the observations above.
