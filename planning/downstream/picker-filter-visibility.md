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

## Opening the selected document before its folder scan finishes

A second check on the same 100,000-file folder showed a delay after
Return. A new tab waited for another full directory walk before selecting
the chosen row and displaying the document. Holding just the destination
walk in `WorkspaceIndexFreshnessTests` prevented both steps. Timing the
search itself cannot detect this delay.

For a new tab with an explicitly selected file and a live origin, bind
the destination's own folder, start monitoring and reveal the row first.
Keep the source, selected file and destination checks through the last
synchronous admission and publication. Run the first recursive index
walk separately. There is no borrowed snapshot. Quick Open cannot act
and Folder Search has no root until the destination has a result of its
own. A failed scan keeps the existing unavailable-state behaviour.

Opening a folder, restoring a session, starting a rename and focusing a
document in an existing window retain their original sequencing. A normal
key-window refresh need not restart the initial walk. Real changes can
still supersede it. Closing or rebinding retires that walk, and the usual
root, access and build checks govern publication. Recheck while holding
the walk across activation, a root change and closure. Verify the selected
document, the search state and the final ownership of results in each case.

Cancelling a window task must also stop its active directory walk.
The index owns a detached worker. Cancel that specific worker when the
caller retires and discard even a partial result returned without an
error. A newer generation must stay untouched. Clear the closed window's
own index even if a file change has already started a replacement walk.
Track each scan, including the one started by a file change. Invalidation
must stop that scan even if the window stays open and the opening task
has already finished. The test observes cancellation inside the worker
and checks the actor's
final state after releasing held scans. A switch cancelled before the next
walk starts must also abandon the pending folder. It cannot credit the
previous folder's last ready snapshot to the new request. A subsequent
fresh request still has to find the new folder's own files.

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

## Folder refresh during a replacement

On [the first run of the closing scan change](https://github.com/Joncallim/mostlytext/actions/runs/52672917203/job/163008255484),
the attached French sheet test reported a search wait failure. The
initial lookup had already finished. The message did not distinguish
the second lookup from the one after writing. Neither disk check reported
a failure. The host reported 768 live windows at the time it created a
second alert. This is evidence of load and does not prove its cause.

Keep both real windows, sheets and every disk assertion. Keep the same
200 pauses of 25 milliseconds. Force a search to finish inside the last
pause in a private test build. Require a fresh read of the completion,
the exact paths and outcome at wake. A missing publication must still
fail at its own call site and include the observed state. Do not let
a failed prerequisite reach a destructive button. Check for cancellation
of the old review and the exact write count.

Independently hold a same-folder scan on each side of the write. Use a
gated directory walk and real files so that a faster host cannot silently
skip the overlap. Check that a result excluded before the scan remains
unchecked. A completed write must be followed by a new search even
while the scan is held. Releasing the scan must preserve the result and
both files. Do not start a corrective search, extend any product budget
or infer a product cause from another passing test.
