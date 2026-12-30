# Keep the Return key's target visible after a search

Users can scroll results without changing the keyboard selection. When they
then search again, Quick Open, the command palette and Insert Snippet should
show the row that Return will use. Each list now follows the filter as well
as the selection. Quick Open waits for the matching results. An index refresh
alone must not pull a scrolled list back to the first row. This change keeps
the existing ranking, focus, shortcut and window ownership rules.

## Why this can open the wrong item

[Private build 9](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8203846297)
could display the middle of a new list with no visible selection. In a
100,000-file workspace, Return opened the first of 63 matching files above
the visible area. The command palette still targeted New File while showing
Close Tab near the top. The snippet picker displayed Choice 23 but inserted
Choice 01. Undo restored the original document.

The old views scrolled when the selected row number changed. Filtering
often leaves the number at zero while changing the item and the scroll
position. The two local lists now observe the filter text together with the
index. Quick Open reads the folder index asynchronously. It publishes an
edit counter only with results from the latest valid request. This includes
editing and clearing a search before the first read returns, even when the
completed text matches the previous filter. Stale requests still cannot
publish or open a file. Row zero scrolls to the top. Arrow keys still reveal
other choices with the existing minimal movement.

## Recheck

Run `QuickOpenStaleOriginTests` on macOS with a real window. The scroll
tests start with 60 rows and scroll row 20 into view, leaving the first
row offscreen. Filtering to 30 rows keeps enough results to avoid clamping
the view to the top by accident. Check the actual rectangle of the first
row and the identity of the keyboard choice. In Quick Open also refresh
the same results without editing, then check an edit cleared before its
first read can finish.

For the installed app, scroll a long list with the wheel, filter it to a
different long list and check that the highlighted row is visible before
pressing Return. Repeat with a single match and with a search immediately
cleared. Check the opened path, the command that would run and the inserted
snippet. Undo the insertion and verify the original text and selection.
An ordinary development build can exercise these gestures. Repeat them on
the signed candidate before marking the installed checks complete.
