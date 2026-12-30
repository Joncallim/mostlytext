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
