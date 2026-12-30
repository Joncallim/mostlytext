# Keep Find and line commands on the chosen selections

When a phrase occurs twice with shared letters, an earlier hit can hide
the text the user chose. Find should still locate that phrase inside
the selection. Opening a literal Find from the editor should also let
the user replace the selected occurrence directly. Keep matches in the
original document so word boundaries, line anchors and replacement
coordinates stay accurate. Do not add matches that overlap one another.

## Baseline and journeys

This amends [editor search](../epic-22-implementation.md) sections 6.14,
10g and 10w for [#6](https://github.com/Joncallim/mostlytext/issues/6) and
[the F03 reproduction](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8191697311).
The baseline is [build 9](https://github.com/Joncallim/mostlytext/commit/c7e2e0fc679329d14e3c3d7aeb831d617a87282f).
The [release requirements](../RELEASE_HARDENING.md) still apply.

Select the last two words in `cat cat cat` with In Selection enabled.
Find supplies the right query, then claims there is no result. Repeat
on rows two and three of five identical CRLF rows. Starting with the
option disabled moves the selection to rows three and four before the
user can turn it on. The first pass had already advanced past the
chosen start when it rejected an earlier hit. The whole-word bug in the
old substring implementation still rules out slicing the text.

## Ownership, scope and ordering

- The editor model owns the live selection scope. Keep existing rules
  for a caret, dismissal, lost scope, edits, remounts and replacement.
  Use the existing package boundary to give the single-buffer engine
  a concrete document range. Keep folder search and its caps unchanged.
- For a scope, start literal and regular expression matching at its
  lower UTF-16 bound. Keep original document coordinates and neighbors.
  Require the whole result to fit, including the carriage return added
  by newline normalization. Preserve real word breaks and line anchors,
  lookaround context and the existing greedy match at the far end.
  Clamp a valid start with an overlong upper bound. Reject a start
  past the document even for a zero-width regular expression. A
  rejected whole word does not consume its text. In a selection
  resume at the next possible word start, including inside a rejected
  phrase. Only accepted matches reserve a non-overlapping interval.
- For an explicit literal Find opened on selected text in the whole
  document, prefer the chosen hit when it is eligible. A prior hit that
  straddles the chosen start yields to it. Keep earlier disjoint results
  and continue in order after the chosen phrase. In ambiguous repeated
  text this can change the non-overlapping count. Replace All and
  Select All must operate on the same displayed list. No preferred
  hit for arbitrary regular expressions, empty selections, navigation
  or an ineligible whole word. An input change or dismissal must not
  carry a preference to a new document. Repainting unchanged results
  cannot silently retarget a replacement.
- Keep the existing detached matcher, input checks, cancellation,
  generation ownership and two-second regular expression deadline.
  No second document scan or document copies. Verify the selected
  occurrence at most once against the source. Full-document literal
  search without an explicit selection and folder search keep their
  existing ordering. No new parser, storage, permission, network,
  file-format, translation or export behavior.

## Implementation and proof

First capture failing model and mounted Find cases. Then adjust
`EditorFindModel`, the existing `TextSearchEngine` and adjacent scope
documentation. Compare exact selected offsets, count, navigation,
replacement and bytes, including whole words, adjacent repeated text,
lookarounds, line anchors, mixed terminators and supplementary scalars.
Retain the original timeout, stale-work and non-overlap tests. Check the
unchanged callers with focused package and mounted app runs, then the
selected hosted checks. Keep failed controls and any installed repeat
separate. Reverting these edits restores the earlier matching policy and
requires no data migration. Check the exact final signed application
before declaring the release path complete.

## Preserve multiple ranges during line history

The live [F12 check](https://github.com/Joncallim/mostlytext/issues/17)
exercises the same ownership rule after a command. Select the first two
lines in `a\na\nx\nb` and Option-click before the final letter. Removing
duplicates moves that second caret from 6 to 4. Undo and Redo on build 9
restore the text, but the next keystroke goes to offset 1 alone. Sorting
`zz\naa` with a separate caret inside the fourth line fails similarly.
The pure transaction computes both positions. AppKit only knows the
ranges it replaced, so it cannot restore the untouched caret on replay.

Use the editor's existing line-move history owner for Sort Lines and
Remove Duplicate Lines. Keep the command's actual primary and the full
ordered ranges on each side of the native edits. Maintain one native
history step, automatic or explicit grouping, marked-text, read-only and
pending replacement checks, and discard old ranges on a model change.
Do not write editor selections to disk or change session restore. F23
requires preserving the true primary through relaunch. It does not
define a new file format for persisting secondary selections.

Test in a real mounted editor before and after, including two changed
blocks separated by an untouched caret, shrinking text, repeated replay,
a lower primary, subsequent typing, no-op commands and replacement. Keep
the signed failure distinct from the repaired development runs. Rollback
uses the previous command routing. No saved data needs conversion.

## Keeping the gaps between matches through Undo

[The signed 100-match case](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8195231096)
exposes a second way the native edit can lose the chosen ranges. Above
64 edits, one native replacement contains every gap between the matches.
Undo restores all bytes but selects that one span. Typing then replaces
even the parts the author never selected. Smaller groups have individual
native edits and can also lose their original ranges and primary.

Use the same per-document selection history around validated transactions.
Keep their existing native text operations, grouping, coalescing boundaries,
line indexing and document notifications. Preserve both endpoints when
the original selection has multiple ranges or a single native replacement
would cover the gaps between disjoint edits. Single-range native typing
stays native. The selection metadata must never run alone for a rejected
edit or cross a replaced document. Composition stays with AppKit.

The primary on the first visible row should remain visible when the
combined replacement ends many pages away. Correct only the displacement
caused by the edit or replay. Do not leave a delayed scroll that overrides
later user navigation. Check the per-range and combined paths, repeated
Undo and Redo, subsequent typing, a lower primary, Unicode and CRLF,
the million-byte wrapped file, unchanged document admission, the 100-caret
insertion budget and the original signed steps in the repaired app.

## Drawing the other carets after the document wraps

With line 60 primary among 100 selections, typing and Redo kept the right
characters but the insertion ended up about 19,800 points above the view.
Repeating the scroll inside the command still failed. A paired mounted
check kept the same edit, frame and native insertion lookup. Resolving all
99 secondary positions during drawing moved the primary after the scroll.
Asking for positions only in visible paragraphs kept it on its row.

Use the existing paragraph lookup with the text container origin removed,
including partially visible rows and the insertion at the end. An unknown
visible range still uses the native lookup. Restrict only the drawing work.
The full selection and its primary continue to own typing, Undo and Redo.
Do not schedule another scroll or change the history and session formats.

An additional end-of-document case exposed one limit on this approach.
The last paragraph spans 99,994 units before the edit. The clip includes
blank space below the text. The highlighter deliberately stops searching
for the end after 65,536 units. Its all-or-nothing range was unavailable
here, and drawing fell back to asking about every earlier caret. The first
edit in the development app left the active insertion offscreen.

Resolve the two clip edges independently for caret drawing. When only the
top edge resolves, skip the earlier paragraphs. When only the bottom edge
resolves, skip later ones. With neither edge, retain the native lookup.
This does not change the highlighter's limits. A very long paragraph can
still include many carets. The check verifies that all 100 targets stay in
the edit, while none of the preceding 99 paragraphs is a drawing candidate
for the last row. Check the active row and all bytes through Undo and Redo.

## Undo while the status bar counts

The first drawing repair kept the edit and Redo visible. Undo could
still clip the selected word. A whole-window trace in the development
app showed the word fully visible when the transaction ended. The editor
then grew from 489 to 506 points while counts were pending. It shrank to
489 without returning the bottom 17 points to view.

Use the existing end-of-document resize handling when the primary of an
editor-owned multi-selection ends at the bottom of the text. AppKit can
report the first of the matches instead. Require the live selection to
still match. Keep the existing checks for focus, composition, revision,
active navigation and a reader who has scrolled away. Do not schedule
a later reveal or move the selection.

The mounted control uses two matches and the same 17-point difference.
Before the fix, the bottom of the word after Undo was 1421.6 and the
visible edge was 1419. The same cycle with the reader above the bottom
must leave that reading position alone.

One trailing space after the match, or a further three words on the same
row, reproduced the clipping with the first resize fix. Protect the last
visual row, including a single selection or insertion. Keep the direct
end insertion check. Otherwise consult only the last line of an already
laid out final fragment in the viewport. Keep the active range through
tiling and cancel when the user changes it. A different row in the same
wrapped paragraph does not qualify.

## Undo in a window without application focus

At `316f076b`, the same wrapped row test passed in the activated app
host and failed in the package runner. The editor remained the window's
first responder in both. The latter run lost the middle word by 112
points. The final word could be more than 37,000 points beyond a
temporarily shortened document frame. The selected ranges and source
bytes were correct.

Keep the transaction's reveal inside the existing source navigation
request. For Undo or Redo of multiple targets, finish the viewport
and native layout even when the paragraph did not require relocation.
Check the actual insertion segment at the start of the author's primary
range. Use the existing synchronous correction for any missing edge.
Recheck the full selection, first responder and reveal ownership before
scrolling. The native first word can be different from the word the
author chose. A new primary, focus change, composition, new navigation,
replacement or teardown must win.

Moving the reveal to the end of the Undo group on its own did not fix
either case. Finishing layout alone repaired the final paragraph and
left the middle failure. Measuring before layout settled was also
insufficient. Exercise the two operations together in both hosts.
Single-caret typing, source-map jumps and the highlighter keep their
existing budgets and routes.

## Keeping an unwrapped primary in view

With wrapping off, the document frame can be narrower than the visible
text requires. Native scrolling alone cannot reach a primary selection
beyond that frame. A secondary selection at the left edge can also be
the one AppKit reports first.

The editor keeps the full selection while laying out the primary on the
initial edit and on history replay. The [column correction](unwrapped-keyboard.md)
uses the actual glyph position, ruler and scrollbar insets. Only that
correction may move the horizontal origin for an unwrapped primary.
It must yield to newer input, including a change in clip position during
a bounds calculation. No delayed scroll or second attempt runs after a
rejected measurement.

The mounted test uses a 376-point window with both scroller styles.
Select the first four characters and the word at offset 2,205 with the
latter primary. Type Z, undo and redo. The first run on the combined
editor put the primary glyph between x=1,221 and x=1,382, beyond a
visible right edge of 359 or 370. All six text and selection checks
passed while the insertion rectangles were empty. Verify the glyph and
native insertion rectangle at offsets 2,203, 2,205 and 2,203. Interrupt
the correction both at the clip constraint and during the final check.
The first repair passed visibility but displaced a newer scroll at both
points. Keep both regression checks.

## Observing the rendered Preview during replacement

The hosted test at `abc00580` obtained only two stable reads during
setup. A separate optimized VM run at `316f076b` took 10.095 seconds
to recognize a draw that took 0.023 seconds. Both later diagnostics
showed the intended marker. A separate run with the same optimized
executable completed the case. This isolates an observed cost of the
test's image reader. It does not establish the cause of the first
hosted failure or measure display latency.

The fixed ASCII row test can use Vision's fast recognition on the
entire freshly drawn clip. Require the exact marker once, immediately
followed by the next expected label below it. Reject a substring, a
duplicate, the old version of the row or another part of the source.
Keep the independent five-second deadlines, fresh viewport draws, image
and geometry comparison, three stable image observations or twelve
native observations, focus and scroll checks. Free-form headings retain
the accurate reader. No app code uses the image reader.

The new marker check is the fourth viewport test. Run all 71 Debug or
72 Release methods in the initial selection. When deliberately replacing
the scroll container, require the three mounted failures and a pass for
the independent marker check. After restoring the app, require all four
to pass. Check the individual failures before attributing them to the
same cause. The earlier inventory rejected the added test before launch.

## Holding the next file while closing a restored tab

[The first run on 78d20092](https://github.com/Joncallim/mostlytext/actions/runs/52647511381/job/162924560991)
reported one failure in 1,123 app tests. The wait for the next queue
entry expired in `closingADeferredTabDoesNotReopenItWhenTheNextFileArrives`.
The test had yet to attempt a close. Its two-second wait included the
launch delay, reading the first file and presenting its window. An
isolated test copy holding an earlier reader on the first file for
three seconds failed at this same wait. The hosted log gives no timing
for the individual operations.

Use the two existing per-file queue admissions to identify the second
request. Keep the second file blocked throughout the first real window
close. If restore finishes without both admissions, finish the stream
and fail. A test-wide deadline guards cancellation if restore stalls.
Release the held reader and drain launch work on failure. Retain the
existing five-second close check, all retirement, visibility, group and
session checks, and require the second file to be absent during the
close. No production scheduling, file handling or user timeout changes.
Repeat with the held reader and with an unmodified restore.

## Waiting for a command to read its file before dismissing Welcome

[The next run on 8d40da23](https://github.com/Joncallim/mostlytext/actions/runs/52671315961/job/163003067119)
passed the deferred close. The same suite raised two failures, both
at line 247 in the two variants of the waiting command case. Neither
reached the welcome window dismissal. The initial two seconds include
the command queue, unsaved session restore and a real read. The log
does not identify which operation took the time or establish that the
read completed later.

For a controlled check, hold an earlier operation on the command's
file for three seconds before allowing the command to continue.
Separately omit the test hook without preventing the command from
completing. The delayed read must enter the hook before dismissal.
An early return, even from a successful command, must fail setup.
Use the existing completion callback to close the signal in that case.
Keep a one-minute guard on the whole test, the separate two-second
restore admission bound and both five-second checks. Keep the real
file, same-file and atomic replacement paths, restore winner,
acceptance and close receipt checks. No product deadlines change.

The command runs in a separate task. Cancelling the test or failing
an assertion after the read must not let that task publish a window
during fixture teardown. On error stop accepting new windows before
releasing the read, then wait for the handler completion signal, even
if the test task was cancelled. Bound cleanup to five seconds. In an
isolated test copy interrupt the two cases after entry, once with
task cancellation. Observe the command handler returning before
teardown and check that no late file window appears.
