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
