# Retry the operation that actually failed

This extends the save and recovery work in [#491](https://github.com/Joncallim/mostlytext/pull/491)
for [#17](https://github.com/Joncallim/mostlytext/issues/17) F01, F10, F15 and F22.
It retains the [save feedback](../../../issue-57-findings.md#symptom-2a--save-has-no-progress-or-failure-feedback)
and the [destination checks](ownership.md). Main at review was
`411216c05135fa01ac3517c6d3d6fe731b81de57`. The working branch already
had the destination, session and draft changes at `e584289b`.

## What the user needs

* Editing A and choosing Save As B does not authorize a write to A. If
  the initial choice goes stale or the write fails, Retry must ask for
  a fresh destination in the same window. Cancellation writes nothing.
  A different file at B must survive. Preserve the latest edits.
* If a user chose a file encoding, a retry keeps the same encoding and
  byte order mark. An ordinary save keeps its normal behavior. An
  unrepresentable character still stops the write and names the
  attempted encoding.
* A cleanup error may offer Reveal only for an actual recovery location.
  A document ID can be a UUID or a serialized URL. Neither is a path.
  Keep cleanup pending across repeated failures. Preserve the current
  error when an earlier operation finishes late.

## Ownership and failure modes

Workspace already owns the failed save, document lifetime and recovery
action. Keep the attempted command with that failure. The value must
carry no document text, destination authorization or retained window.
A new error, dismissal or different document invalidates the old action.
Dispatch on the main actor through the coordinator's explicit window
commands, which already handle close, panel admission and writer checks.
Continue to use the existing revision checks on disk. Do not retry an
old destination or let the current key window choose the file.

Pass precise recovery errors through the retry path. A session or draft
failure without an artifact needs a neutral message and no Finder action.
Use localized native controls, preserve the existing accessibility
identifiers and leave keyboard actions available. No changes to file
formats, privacy grants, persistence, exports, dependencies or update
behavior. Retain only fixed-size intent and the existing document
identity. No content scan on the UI path.

## Verification

Start with temporary files, a fake save panel, a destination that appears
after the panel decision, injected write failures, exact byte comparisons
and repeated cleanup refusal. Cover cancellation, dismissal, overlapping
failures, a different document lifetime and a second open window. Check
the existing save, conflict, cleanup and session tests with the locked
package, then the app tests, lint, catalogs and hosted checks. In the
protected app, repeat with two windows, a real sheet and Finder. Check
the visible file, byte order mark, title, document state, error text,
focus and retained drafts before and after Retry, cancellation and close.

## Recovery notices in narrow windows

The first mounted failure at `0dc2c852` showed a fourth risk here.
For the Polish recovery notice with a 64-character stem, the lower Save
As edge was 11 points outside the visible area at width 228 and 27 points
outside at width 186. Retry retained the correct target and encoding in
the separate two-window test. Scrolling away from the message to find an
action is still a poor recovery path.

Keep the existing file-notice layout, 166-point outer limit, natural
button widths and identifiers. Share the external recovery explanation's
46-point vertical scroller with workspace warnings. Short text should
keep its natural height. Longer text must remain available to scrolling
and accessibility, including the whole filename. No new translated
copy, competing layout owner or menu command is needed. Exercise both
kinds of recovery, the competing file and an already-open destination
at narrow and wide sizes. Keep the existing visibility assertions.
