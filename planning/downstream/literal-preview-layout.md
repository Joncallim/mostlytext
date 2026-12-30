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

Use the exact same display chunks. Keep the final two pieces in normal
layout so the one-line remainder and the end of its preceding piece
contribute their actual height independently of the long interior.
Keep short fallbacks entirely eager. Only the longer prefix may use a
lazy stack. Do not guess a font height or convert a Swift string index
to a displayed line. The first layout must still be bounded. Look for
gaps immediately above the tail and while crossing this boundary, and
reject the approach if a jump or subsequent scroll shows a gap or
clips content. Check the constrained case in both directions, twice,
including after changing the viewport width and replacing the first
and final marker with equal-length text through the live split editor.
A detached editor rejects navigation based on newer model text, so an
out-of-band model rewrite cannot prove selection after an edit.

## Short pieces next to the end

A two-piece ending was insufficient when a one-line remainder preceded
an indivisible over-limit character. Its translated omission label and
the text following it each occupied little space. A jump to the last
heading displayed both of those, with a gap where the lines above the
label should have been. In the ordinary file, a compressed text view
also replaced the line before a piece boundary with an ellipsis.

Use the available wrap width and the text's intrinsic vertical extent.
Measure at least the last two pieces. Walk back over the **displayed**
strings until the ending contains one chunk budget in UTF-16 units or
reaches the beginning. The final piece added is itself bounded by one
chunk. The amount of text laid out eagerly is thus bounded by two
chunk budgets even if a substituted character occupied most of a source
piece. This is a cost bound, not a conversion from characters to pixels.
Defer only the preceding pieces and preserve the same seam between
display strings. Keep a last piece and its neighbour inside the viewport
test in both the ordinary and omission cases. Also read the two lines
straddling an interior transition in one clip. This contract concerns
mounts and actual text. Partitioning the source is still linear.

## A character that fills an entire piece

The line above one character with 16,383 combining marks was missing on
the jump to the final heading. With 16,384 marks it was present. The
first character used a whole piece in UTF-16 but only one position on
the line. The second used the translated omission notice. A budget in
code units alone could not distinguish those cases from a tall piece.

Keep the existing 16,384 UTF-16 unit limit on each displayed piece.
For the ending, measure at least two pieces and continue until they
contain 8,192 Swift characters, or until the beginning. This is the
number of supplementary characters in one full piece. Count the
display strings themselves, including line breaks and translated
messages. Ordinary paragraphs still measure the last two pieces.
With longer clusters this can require more work than the earlier
two-piece UTF-16 budget. Preserve the lines first. Never cut a cluster
or replace an exact fit with the omission message to meet a budget.

Each displayed piece contributes at least one character. After the
first two, stop as soon as the target is reached. The ending can never
have more than two piece budgets in characters, though an unusually
dense run of combining marks can cost much more in code units. This
bounds the initial text by character count without pretending to predict
pixel height. Keep all three native cases and the previous checks for
the content above, below and across boundaries.
