# Reading the start of an unwrapped file after relaunch

## Observation

On 26 December a private Release app from `76964648` restored a
split window with Outline open. The first heading had been edited at
the start, then saved. The status bar reported line 1, column 5.
The restored editor showed only the tail of the heading. The caret
was left of the visible area. Another letter reached the right
position on disk, but the start of the line was still out of view.
Going to the start brought it back.

The test Mac ran 26.6.2 (25G83) at 1024 by 768 points. The saved
window frame was 780 by 553. Line wrapping was off. Editor settings
requested SF Mono at 13 points. The original 1,048,576-byte ASCII
file had 12,481 headings, including the final one. Its SHA-256 was
`ab324bbbd9e042518abac16949cd8258ef3b6ca3b33c1fc2aeea057935216173`.
The source generator is `LargeMarkdownPreviewAppTests.source()`.
Both bytes and session data were checked separately from the screen.

## Ownership and constraints

The session stores a vertical reading position and the selection, but
no horizontal reading position. Restoring a saved selection must not
hide an insertion on a line which is already visible vertically. Do
not pull readers vertically to an unrelated selection, or keep applying
a horizontal correction once they have begun to scroll. An external
reload and a Preview jump have their own existing owners.

First distinguish an offset applied by the scroll view during layout
from an incorrectly drawn fragment. Use an actual restored tab, split
pane, gutter and Preview. Compare the caret in screen coordinates to
the visible clip after layout and after editing. Inspect the origin,
source, selection and the first visible line separately. Preserve the
first failing case before changing production code.

Limit any repair to the owner of the observed geometry. Reject a late
correction after text, selection, window or navigation changes. Do not
measure every line in order to reveal a single visible caret. Cover
an intentional sideways scroll and a reader whose selected line is
out of view. Repeat the keyboard test in an ordinary private app.
## Both edges of a narrow pane

The real ruler overlapped 59 points of a 316-point clip. Measuring
against the raw clip alone passed even with the insertion hidden.
A first-layout shift to the negative left inset revealed the start of
the line. Doing only that narrowed the visible portion on the right.
A reviewer asked for a saved insertion at UTF-16 offset 34 in an
extended heading. The controlled comparison on the same guest found
the regression before typing.

| Mounted Debug build | Offset 4, then 5 | Offset 34, then 35 |
| --- | --- | --- |
| `3916aa17` with the previous layout | 432 and 440, behind the ruler ending at 451 | 429 and 437, inside the right edge at 464 |
| `be43bbc8` with only initial alignment | 491 and 499, visible | Empty insertion rectangle, then visible at 330 only after typing |

These are screen points. Each case uses its own window and checks
both edges of that window. The second test adds 60 ASCII letters to
the first heading. Both cases restore y = 0.1. Also test y = 0 on a
later column. The observer independently checks screen coordinates,
editable text, selected range, Preview readiness and the disk file.

Keep the one-time ruler alignment for new mounts. At the end of an
explicit session restore, use the existing TextKit insertion segment
for one visible row. Reveal it horizontally only if the usable pane
clips it. Never change the vertical reading position to reach a
distant selection. The session owner must still match after measuring
and constraining. A live scroll, edit, jump, marked text or a new
mount takes priority. Do not queue another retry or use the scroll
callback as a permanent caret tracker.

## A frame narrower than its visible text

On `5939306c` the exact-top control at offset 54 could not display
the insertion, even after typing. In all three cases the original
source, edited text, disk bytes and selected range were correct.
`5d39b54c` resolved offset 34 using one TextKit selection segment
and the width after subtracting the insets. It still failed at 54.
A separate instrumented build (`fe02b16f`) measured that column at
441.95 points in a 416-point document frame. AppKit was asked to move
the clip to 254.45 and constrained it to 100. Changing only the text
view resizing mask (`7dd551b5`) still failed. Neither those traces
nor the resizing experiment ship.

The correction makes room for the existing measured text up to the
requested viewport. It never needs to measure every source line to
find the widest one. On `6d1c8c49`, 24 tests passed across five
suites in 25.218 seconds. For offset 54 the horizontal position was
254.45 before and after typing, y stayed at zero, and the insertion
moved from 335.5 to 343.54 inside the pane. See the [first failures
and local hashes](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8087506931).

## Who requested the position

A separate review found that a saved insertion can compete with
Preview. Scrolling a hidden editor's Preview to a short heading does
not change the selection on a long line below it. Revealing that old
column would hide the heading. A file reloaded while restoration is
pending also has its own reading position.

`534fa422` failed four assertions for these two cases and a distinct
vertical precondition in the session control. That first control had
no recorded frame. `f8bb9805` sets the window to 400 by 300 after
installing the view and records the frames. On the unchanged product
the session control passed and the same four other assertions failed.
All three had a visible row with the insertion at x = 650.89.
The first visible column in points was 469.89 for all three.

Each request now has its own identity. Only an explicit session
restore can carry an insertion to reveal. A reattachment can resume
an unfinished request with a fresh identity. Neither Preview's
source location nor a replacement document inherits that column.

`1de9c8a4` passed 26 tests in six suites in 26.439 seconds. The
session alone moved to 469.89. Preview and reload both exposed the
beginning of the heading at zero. Their selections, undo state,
editor and model text matched. Other cases include a saved reader
480 points below a selection, scrolling sideways to 48 and back to
zero, and switching editors with a restore pending.

| Debug guest observation | Log SHA-256 |
|---|---|
| Unwrapped rows and navigation | `18a571f756d0c99755b342f42ea1401448bed00fa53a89dc1c9ec8316051482d` |
| First competing positions | `4057967e1a39512d686d5a1fb51944b909a8f09e49a22a92c606e7ba2a917391` |
| Fixed test size, unchanged product | `81661193f7298aa4f7bb5cad910a96961c292c58630e601a291eb32fb51e31cd` |
| Explicit session only | `3780ba7e02afac548101065dd7a530341cecad039eaaf3d5372d371272343f97` |

## Restoring a secondary tab before its settings arrive

A second window can receive a saved position while the editor is
detached and still has the default wrapping setting. This case
came from a separate review. A positive offset by itself does not
cover a first line exactly at the top.

* On `3fd3b70d` the detached editor with a 0.1-point fallback left
  the caret at x = 650.89, outside the right edge at 368. The app
  run took 55.732 seconds. The separate, initially inactive window
  at zero returned empty insertion rectangles at offsets 60 and
  61. Eight assertions failed. The other three offsets passed.
* `57337500` preserves the saved column until the editor has its
  actual settings. At settlement it checks wrapping, document
  revision, selection, composition, row visibility and whether
  the same request still owns the editor. The wrapped control
  added in `317ea4c7` stays at the beginning of the line. All
  82 focused Debug tests passed.
* In the combined Debug app on `73bc15ad`, all 374 methods
  passed, including the four offsets and their edits. The
  initially hidden window now displayed its insertion at x = 335.5.
  Preview and external reload kept their own positions. Independent
  review confirmed the delayed-mount fix.

| Local receipt | SHA-256 |
|---|---|
| First detached failure | `1ae21490e64cf9d320e2f2f2066f0808bd6ea8b28bca398c1b3890b3a4649ec5` |
| First app failure | `409166d06b71e2f8aa1b20725474bfc2459b758acf175c11f69ffac7b8a27003` |
| Focused rerun | `112e16b38275420d62dde0be3a4468453556ac2740dd85febe134b395e5c9cb9` |
| Combined Debug | `7add2e6bc0ea170263854b31c2c99755cdc4d3636b45561617f70d41b38fd499` |

## Launch and keyboard

With wrapping off in the ordinary Release app on `73bc15ad`, the
1,048,576-byte file opened in Split at offset 3. The entire heading
was visible with the ruler, Outline and Preview. Typing a, saving,
quitting and reopening preserved offset 4 and the full heading
`## aSection 00000`. The next b appeared before Section. Removing
those two bytes from the 1,048,578-byte result gave the original
SHA-256. Undo and Save returned to a. Deleting a and saving returned
the original bytes. The top remained at zero.

An accent check immediately afterwards found a distinct [Undo
failure across Save](../recovery-handoffs-2026-12-24/save-undo.md).
A fresh session with no earlier deletion passed that input sequence.
Do not count the fresh session as proof of the combined case.

## A column still hidden after widening the editor

The [first hosted Debug run](https://github.com/Joncallim/mostlytext/actions/runs/51957229265/job/160642199640)
on `f3a994218b113af2ee6be491dc67c979277b0ccc` lost the insertion
on an unwrapped row in a previously inactive document. The reader
could reach the correct row without seeing where typing would start.
The session should reveal that insertion once while respecting any
newer navigation. Keep this repair inside the session's existing
horizontal adjustment. Preview, external reload and a reader on a
different page keep their current behavior.

The [first failure](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8097166169)
was the background case of
`EditorGutterViewTests.onlyTheRestoredSessionCanRevealAnOldColumn`.
The visible area ended at x = 351 and the caret was at 650.890625.
The document had already widened to 826.390625, the expected origin
plus the clip width. The saved vertical offset was 0.1 and the final
origin was 0.10000000000002274. The hosted log records the result
but does not identify which geometry check stopped the scroll.

The [full package group](https://github.com/Joncallim/mostlytext/actions/runs/51957229148/job/160642199815)
and the separate editor group each reported one failure, across
4,381 and 1,370 tests respectively. Their five reported geometry
lines match byte for byte. The [first editor artifact](https://github.com/Joncallim/mostlytext/actions/runs/51957229265/artifacts/17920722566)
has SHA-256
`272c9583696031a12d780ff9b14c02a47e503cb9968eb57b2b5ea7da04f0bd25`.

### How to distinguish rounding from a new scroll

Measure the clip before and after expanding the text view and after
constraining the target. Use the original session fixture with both
scrollbar styles. Compare any change to the result of converting
the saved y coordinate to the opposite edge and back. Reproduce the
missing insertion with a mounted test before changing the editor.

A safe adjustment must retain the current y and keep the current
window, document, clip, request, selection, revision, wrapping and
input ownership. A changed horizontal position, a resized viewport,
or a real vertical move must supersede the old measurement. Test a
competing scroll even when it leaves the origin unchanged. Keep
the existing bounded layout and single settlement. No later scroll
or polling is needed.

### What happened during the resize

With macOS 26.6.2 (25G83) and overlay scrollbars, the unchanged
fixture passed. Selecting permanent scrollbars on the same mounted
window reproduced the hosted background failure in Debug and Release.
The saved selection and text were correct. The horizontal origin
remained at −32, leaving the insertion point outside the window.

A traced copy isolated the failing comparison. At a window size of
400 by 300, the clip measured 383 by 283. The editor grew from 400
to 826.390625 points wide. The clip's vertical origin changed from
0.1 to 0.10000000000002274 **inside the width assignment**. Its
size, horizontal origin, insets, document height and session stayed
the same. The exact bounds check then rejected the horizontal move
before constraining the destination. The matching overlay clip had
a height of 300, so its vertical origin had already been limited to
zero.

Tiny numeric errors explain only part of the failure. On a 2× display,
a saved y of 0.25 became −0.25 during the same operation. Converting
each position to its distance from the opposite edge of the document
gave two observed outcomes across 54 measurements. The distance was
unchanged or increased by one physical pixel at a fractional position.
Changing the frame through the size setter alone still missed 19 of
the 30 offset cases.

The editor now checks that the document actually widened while its
height, clip size, insets and horizontal origin stayed fixed. Only
during that assignment can the two measured vertical outcomes pass.
The horizontal move uses the previously bounded vertical position.
This keeps a negative intermediate offset out of the stored session.
The next bounds measurement must match exactly.

### Which action takes priority

The last check used to read the bounds before asking which view owned
the document. A 0.125-point scroll during that lookup could be replaced
by a jump to x = 657.697265625. A separate check during review showed
that a native selection change inside the final bounds read could still
jump to the abandoned column. Both failed before their respective
repairs. The editor now reads the scroll view and geometry first and
checks the live selection, composition, document revision and session
afterwards. An explicit navigation to the same position also cancels
the old request.

A real scroll notification cancels the restore even if it coincides
with the one-pixel shift. The test calls the production handler during
the frame change. It does not exercise a physical mouse. An unannounced
programmatic clip change with exactly the resize signature inside that
setter would be indistinguishable from the observed frame adjustment.
There is no delayed retry or change to the saved document format.
