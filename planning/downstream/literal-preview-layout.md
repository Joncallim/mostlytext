# Opening a long plain-text fallback in Preview

## Reader and scope

A single very large paragraph can block a window even when the outline
has only one entry. A reader should see the first lines, reach the last
heading, edit it and get back to the start. Keep every authored byte.
The oversized paragraph continues to display as literal text. There is no
new option, limit, format or renderer.

This is the oversized-block case of #18 on
[52c2f2fb](https://github.com/Joncallim/mostlytext/commit/52c2f2fb70d0162f7d69e0ef330e002ac03c049a).
The [earlier paging design](issue18-paged-preview-2026-11-29.md) now
uses a measured window of pages for large block lists. That does not
bound the work inside a single block. In a clean Apple silicon guest
with a populated session, private build 9 displayed the source before
the right pane. Of 99 samples the first complete top crop matching the
settled heading and text was frame 82, about 13 s after the guest open
request. A separate sample on the reversed file put 517 main-thread
samples into SwiftUI text measurement. Neither observation identifies
the time of an individual layout operation.

## Boundaries

* Keep the parse budget, source map, block IDs, one measured block per
  heading or paragraph, top-level page sizes and scroll authority. Do not
  flatten paragraph chunks into additional Markdown blocks.
* Only the existing Preview fallback may defer layout of offscreen
  pieces. It must retain the same display strings, order, line breaks,
  monospaced style and zero spacing. Preserve the existing translated
  marker for one indivisible over-limit grapheme. Leave authored data,
  selection, clipboard, file reads, resource grants, export, Quick Look,
  normal Textual and diagram rendering alone.
* The existing chunker stays responsible for newline and grapheme
  boundaries. SwiftUI on the main actor owns view lifetimes. A changed
  source must update the text even when the number of pieces stays the
  same. Do not start a new task, add waiting time to the scroll path, or
  reuse positions or strings across document revisions.
* Reject an optimization if its estimates hide the final heading, lose
  content, clip the return trip, or make already measured scroll targets
  unstable. Preserve the failing evidence and change the implementation
  before landing. Keep both the 50 ms deferral and the existing large
  Preview check separate.

## Investigation and verification

1. Reproduce with the current fallback. Use the existing opt-in Preview
   measurement in a mounted app test to count distinct pieces actually
   appearing at first display. Scope the report to the exact parse.
   Require real content in the scroll clip, with bounded initial
   realization independent of the rest of a 53,000-line paragraph.
2. Try a local lazy stack only inside the fallback. Check both ends
   and return with the existing native viewport reader. Exercise
   repeated line endings and the existing grapheme, literal fallback
   and marker controls. Do not claim a win from a placeholder or an
   improved callback time. Stop if the nested stack changes visibility
   of a later target.
3. In the protected Mac repeat the two 1,007,009-byte files, with
   `## Final` before or after 53,000 copies of `ordinary paragraph`
   terminated by LF. Check actual pixels while loading and navigating,
   edit the last heading, Undo, compare the full source, and verify
   a narrow window and a return trip. Run the locked Preview tests,
   the existing paged 1 MiB check and the selected app tests. Check
   integration with the other fixes and repeat on the next signed app.
   Any first failure stays visible. This change does not authorize
   publication.

## What the mounted comparison changed

The original eager stack mounted fourteen pieces on first display with
12,000 repeated lines. A single lazy stack mounted a bounded subset and
could reach both surrounding headings. That test missed an important
detail. In a second fixture twelve tall pieces precede a one-line tail.
Jumping to the last heading with the whole fallback inside a lazy stack
left its viewport blank above the heading. A heading by itself is
insufficient evidence of a correct landing.

Measuring the last two pieces separately kept the one-line remainder
and the end of the preceding piece together. A compressed text view
still replaced the final line of a full piece with an ellipsis. Giving
each piece its intrinsic vertical extent at the proposed wrap width
restored the line.

## Why counting text failed

* A single oversized character can leave a short piece, the translated
  omission notice, then another short piece before the final heading.
  Measuring only the last two left the short piece above the notice
  out of view. Covering at least 16,384 displayed UTF-16 units fixed
  that input.
* One character with 16,383 combining marks filled that entire budget.
  The line above it disappeared. Counting Swift characters instead
  restored that line, both when the character fit exactly and when
  adding one more mark made the omission notice appear.

## Measure how much of the ending actually fits

The count of Swift characters can also be misleading. On a variant
with 8,192 zero-width spaces, the line below the omission marker
filled the count budget while using very little vertical space. The
last heading was readable but the lines above it were missing.

Use the height already available outside the Preview scroll view.
Pass it only to the oversized fallback through SwiftUI's environment.
Keep two pieces in normal layout initially. Measure their actual
combined height with the existing geometry API. If their height is
less than the viewport, double the number of measured pieces until
one viewport is covered or all of the text is measured. Keep a
single lazy stack for the prefix. Do not add placeholder heights,
change any scroll target or synthesize a scroll event.

The measured count belongs to one oversized block in one source
revision and only grows. A width or font change can request more
context. Ignore a stale measurement after growth. Reset for a
replacement source. A larger ending cannot recursively request
the same count, and growth has at most logarithmically many steps.
A short block or exceptionally compact input can need all pieces.
Each individual text view is still capped at 16,384 UTF-16 units.
There is no assumed conversion from encoded length to lines, or
fixed total character bound on a screenful. The mounted test
limits the number of pieces appearing in tall, regular paragraphs
and checks the compact endings directly in the viewport.

Test the constrained case in both directions, twice, including after
changing the viewport width and replacing the first and final marker
with equal-length text in the live split editor. A detached editor
rejects navigation based on newer model text. An out-of-band rewrite
cannot prove selection after an edit. Read both sides of a transition
inside the paragraph in one clip too. Partitioning still scans the
source. This work changes how many pieces need text layout, without
changing source splitting or the per-piece limit.

## Comparing the two apps

The installed app was private 1.0.0 (9). The new app was an isolated
Release build with the pending editor, sidebar and file changes too.
Its `MacDown2` Git tree was `257f8f508262d1d5468e2208041324b8e10228ec`.
The comparison used one Apple silicon guest running macOS 26.6.2.
Neither app was modified between launch and capture.

Open `First.md` in split view. Use UTF-8 without a byte-order mark,
LF endings and a final newline. Write `## Final` on its own line
then 53,000 lines of `ordinary paragraph`. This is 1,007,009 bytes
and the same number of UTF-16 units. The SHA-256 digest is
`3cf551d4f3512687a5531f42073453fee93c1478c925a6ffbb3fa9d44c6400ad`.
Time from the request to open to the first captured image whose
top section of both panes matches the final one. At twice the
logical resolution the rectangle runs from (48, 100) up to but
excluding (1224, 297). Compare the red, green and blue bytes.

| App | First matching frame | Elapsed | Later differences there |
| --- | ---: | ---: | ---: |
| Private build 9 | 82 of 99 | 13.024 s | 0 |
| Development | 20 of 102 | 2.310 s | 0 |

Both final regions have SHA-256
`0adf467705963dc7ff0c49c00d1deab4e87ba0b798af7d962ed319c16a8394fb`.
These are single observations including transport, with no control
for warm caches. They measure neither a complete document paint
nor a keystroke. They cannot attribute the whole improvement to
one change.

Move the heading to the end and repeat. On the development build
activating the heading text selected eight units starting at zero
in the first file and at 1,007,000 in the second. A shorter example
selected 17 units at 196,563. Typing one character after the heading
prefix changed the editor digest and marked each file dirty. Undo
restored all three original digests, insertion points and clean
titles. The six originals in the test folder kept their exact bytes.
Check adjacent lines at the narrower width too. In the short example
we could read “Golden yellow bird” and “Copper garden” together with
the ending heading. The default insertion point on first open and
the area around a sidebar label need separate input checks.

Run `OversizePreviewLayoutTests` in the mounted app test host with
`HeadingPreviewAppTests`, `MathPreviewLiveSourceTests`,
`DiagramPreviewRecoveryTests` and `SecuredHTMLPreviewNativeTests`.
The four-ending Debug run passed 23 tests. The Release run added
a fifth ending requiring repeated expansion, a resize before editing,
and `LargeMarkdownPreviewAppTests`. All 24 passed in 75.556 seconds.
The latter includes the separate 1 MiB document with many short
blocks. An earlier first-render timeout while running concurrent
builds remains recorded despite a pass when isolated. Repeat the
comparison with the next signed app.

The first Debug package run in the guest lacked Xcode's catalog
compiler. The first optimized package build omitted test access for
`TextFilters`. Keep both failures. With the lockfile enforced and
`-Xswiftc -enable-testing` for that test build, all 1,089 tests in
156 suites selected by `ExportDiagramIntegrationTests|ExportServiceTests|PreviewTests|OutlineUITests|MarkdownEngineTests`
passed serially in the guest. The one catalog test excluded there
(`onlyTheGeneratedOmissionUsesTheViewLanguage`) passed on the Mac
with all 12 `OversizeTextChunkerTests` from the same Release build.
These overlapping selections are separate observations. The packaged
app contains none of the test drivers.

## Keep a new jump in control during layout

In the [protected checks](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8305435055),
Preview sometimes showed the middle of a long paragraph after a jump to
the final heading. Another check reached the end but missed two adjacent
lines when it scrolled back into the paragraph. Keep these observations
separate.

A trace on [0e09fc64](https://github.com/Joncallim/mostlytext/commit/0e09fc6467a07b09bea434e362b9604963103447)
showed that the first offset change can still belong to an earlier layout
restore. That restore sends an immediate scroll command. It cancels the
check that would detect an interrupted jump, even when both commands name
the same heading.

Keep both operations in their existing owners. When an unpaged Preview
takes a precise jump for verification, retire the old layout schedule.
Invalidate queued work and reject later geometry or height reports for
that restore. Keep normal content restoration on the next frame. Keep
the same selection, source check, motion settings, settle interval and
single correction. A new command, gesture, frame or disappearing Preview
still wins. Leave page navigation and literal layout unchanged.

The interior test used eleven twelfths of the document height. That
height includes estimates for offscreen text. In a narrower window the
reported height changed from 165,753 to 173,672 or 176,869 points after
the test moved the clip. Both jumps to the last heading had already
passed their landing checks. In each case a diagnostic measurement from
the new bottom found the two missing lines together.

Measure the height of one group of short, unwrapped fixture rows in the
same font as the literal text. Place the clip one group back from the
end, leaving room for the short remainder and final heading. Account for
one change in the measured document height during layout. Keep the same
five-second limit and require both complete lines in order in one drawing
of the clipped viewport. Never move again in response to a failed text
match. Keep the original end checks, first-display bound, narrower window,
edit and return trip.

Verify the command order with queued and late layout reports, an
interrupted jump and a fresh layout. Run all five endings and the
restoration controls in the protected optimized app. Retain the
[original failures](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8305435055)
and recheck the same files on the replacement signed app. The traced
cancellations show a missing safeguard. The uninstrumented miss at
the final heading has no trace that can establish its precise cause.
