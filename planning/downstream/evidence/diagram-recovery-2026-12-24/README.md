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
