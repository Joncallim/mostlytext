# Private build 9 · editing mixed Markdown

[Issue #8](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-8213928898)
tracks two missed targets. When you type in a large file, the editor should
stay available and Preview should catch up to the last change. A list, link,
formula, code fence or heading must still mean the same thing in both
Preview and export. The original test includes a table and a quote in each
section. A large paragraph alone does not exercise that work.

## Starting point

Main `0c9bb9d7440f725c58a5880b8849e15309d7f7d0` still contains the build 9
parser. E06 measures a full 1 MB parse under 150 ms. E07 measures 150 ms
from the last edit until the model is ready, including the 100 ms delay.
The older model builder has become `PreviewBlock.blocks(from:text:)`.
Measure visible output separately. The 1.0.1 highlighting exception does
not apply. Neither a debug ceiling nor an average erases a miss.

The guest took 194–267 ms per parse and 372–716 ms including the wait
and slices. Measuring each stage separately showed that most time went
to creating and walking a general editable tree. Simply resolving the
node type once still took 181–209 ms on the development Mac. A read-only
walk over the same parser result did substantially better. These are
observations with separate instruments. They do not qualify the app.

## Boundaries and order

1. In the already pinned Swift Markdown fork, add an internal-use Swift
   snapshot of the structure needed by the editor. Share the existing parser,
   extension registration, original positions, code contents and actual
   reference uses. Copy only owned values before the original tree is freed.
   Keep Swift Markdown's heading text rules, including rich inline content,
   and its extra table body level. Preserve the ordinary Document API and
   keep a conversion from it for directives, unexpected syntax and comparison.
   Leave the C runtime, package graph, renderers and resource policy alone.
   Stop on any parity difference. Review and merge the fork before pinning.
2. Only ParseEngine imports these types. The existing large-stack worker
   owns the complete parse, the block converter still repairs overlapping
   ranges and the source projection still validates byte coordinates and
   limits nesting. Keep the whole-body authority for references, disable
   facts on NUL, preserve the YAML guards and publish only MostlyText values.
   Compare both modes with the prior owner, including deep nesting, tables,
   empty cells, tasks, rich headings, Unicode, mixed newlines, malformed
   fences, image/link uses and original bytes. Update pins and notices together.
3. Keep the 100 ms quiet interval for publication. E07 D7–D8 assumed the
   engine could start *after* the whole interval and still leave time for
   display. Overlap bounded off-main preparation with that interval on
   expensive documents. Coalesce bursts, bound starts, and preserve the
   uninterrupted small-document path and immediate open. A newer edit,
   option change, close or immediate parse revokes the old right to publish.
   Check the generation after every suspension. Physical work remains busy
   until it returns. Never replace the last good pair on error. Stop for
   excess work, unpaired text, stale revision, early or lost publication.
4. Compare exact slices, stable IDs, source authority and the original
   fixture and edit sequence. Report the wait, parse and slice costs as
   observed. Overlap cannot prove that parsing and rendering fit in 50 ms
   on their own. Preserve misses and test the original path under load.

## Verification

Use locked Swift package tests, the CI selector, release and debug
comparisons, the serial app suites on a disposable guest and an independent
review of each affected boundary. Recheck strict compliance. Use the same
1,000,022-byte and 10,000,020-byte inputs. Check heading navigation, typing,
Undo, rapid replacement, tab changes, Preview and exported links in the
ordinary development app. Repeat installed checks on a fresh signed build.
Keep private build 9 unchanged. Neither the update feed nor the public
downloads are part of this repair.

## Time spent slicing

On the disposable Mac the first foreground trial with overlap gave five
model times of 129–135 ms. A second trial, after preserving the quiet
period through parser errors, took 132–277 ms. Two edits missed. The
last waited 233 ms to receive a document. Slicing alone varied from
26 to 46 ms across those five edits.

Preserve the existing ID calculation on exactly the same bytes. Pass
the two UTF-8 buffers directly to CryptoKit during their scoped lifetimes
and read the UUID from the same first 16 digest bytes. Avoid per-block
Data and Array copies. Do not cache across documents or change anchor
authority. On the development Mac the isolated comparison matched every
one of the 26,814 prior IDs eight times. Check both text forms and the
line numbers in a regression. Re-measure the complete model.

For serial timings, run from the repository root on a quiet Mac.

```sh
swift test --package-path MacDown2/Packages/MacDownKit --force-resolved-versions -c release --no-parallel --filter 'ParseEnginePerformanceTests|PreviewPerformanceTests'
```

The tests use a 1,000,022-byte ASCII document with 3,831 headings, SHA-256
`0df4b002cde409a4f9bdb2c6e7306289cee7f2011406e779c3f285edf06c3848`.
The first test measures a complete parse. The second includes the
100 ms publication interval and source slicing on the main actor after
an edit. Run the broader suites separately to investigate contention.
Keep slow runs and cold starts in the record.

## A window disappearing while a file moves

The [first app run](https://github.com/Joncallim/mostlytext/actions/runs/52716529826/job/163151484961)
lost the saved window and the restored draft in the Finder move test.
The test removes the window directly during publication. An actual
user close makes a separate decision to publish the surviving windows.

The session writer rejects a destination if its owner leaves. But changing
the title can already have scheduled another save. Waiting for that save
after the move reproduced both failures and recorded one empty write. This
also happened when the timer expired during the explicit write and the
scheduler tried again afterward. This explains the controlled failure.
The original run did not record the order of its writes.

Keep pending saves with the window lifetimes that requested them. A timer
must not infer a close because a window disappeared. A new structural
request captures the new set of windows, so a deliberate last close can
still save an empty session. Keep recovery ordering, explicit Save As,
Quit and the 300 ms delay unchanged. Exercise both orders, an intentional
last close and a surviving peer. Check both the saved URL and the exact
restored draft. This uses a controlled loss of ownership in the test.
It does not establish a lost draft on the installed app.

A review case used a real close during Quit, refused the session write
and edited the surviving dirty window once. The first fix kept requiring
the closed window after Quit failed. Refresh the set on a real close even
while timers are suppressed. Verify the saved session and recovery text.

## The first long paste in split view

[Signed build 9](https://github.com/Joncallim/mostlytext/issues/19#issuecomment-8222241405)
pasted the exact text but left the first lines on screen. The insertion
was on the empty line after the last CRLF. In the mounted regression,
the last insertion segment reached 138,449 points while the clip ended
at 326. A short replacement stayed visible. Asking AppKit for the first
character rectangle returned zero on that empty row, so use the TextKit
insertion segment and compare both edges with the clip. Repeat with
the real split window and the system accessibility reading.

Keep the native single paste and its undo group. AppKit can delete the
old selection before inserting the clipboard. Only after that command
returns can the editor measure a new frame for the final caret. Check the
same mounted editor, selection and revision change before using the
existing synchronous source reveal. Leave typing, composition and
multiple selections on their current paths. A later scroll must win.
Do not use a timer or republish the text to repair the view.

A separate test navigates to the top from the native change notification.
The first repair scrolled back to the insertion after that navigation.
Reserve the pending reveal before the command. Any newer viewport request
cancels it through the existing navigation and replacement path. Only a
still-current request may start measuring the destination.

Waiting for the native operation to return matters in both directions.
In a development trace the change observer scrolled to zero. The native
operation then returned at 138,143 points even though the editor's own
reveal had been cancelled. Hold the latest nonselecting source jump until
that return, only while the underlying text stays unchanged.
The line index can report the finished text before the editor increments
its revision. Track character changes during this synchronous command
so later writes invalidate a jump even at the same length. Attribute
changes alone leave it valid. Conversely, a selection change during
Paste must cancel the older reload position without cancelling the new
insertion.

## Paste, Redo and the first replacement layout

A development Release window (tree `ae9af8a9e79a1d7b0649d13753267566513177d5`)
kept the first insertion visible after the paste repair. In Split, the
editor reached the end while Preview stayed at the beginning until the next
edit. Type one character, undo twice and redo once. The first Redo restored
the right bytes with the insertion at y 5,707 outside y 153–680. The next
paste and Redo without intervening typing kept the caret visible but still
left Preview at the start. Keep these observations separate from the
original signed paste result.

### Mapping ownership

On the mounted window, replace a short document with 900 CRLF headings,
then move to section 810 in the same main-actor turn. Before the new parse,
the editor's first visible line was 1,608. The controller held line 2 for a
short first document and no line for a blank one. After the parse the
rendered viewport still showed the top in both cases. The published map
clamps a new offset to the old last line. With no blocks there was no
destination to remember. A line number cannot be recovered later from an
already clamped position.

Resolve the current paragraph against the editor's incremental line index.
If the published source length or local line differs, or blocks are absent,
carry the new line through the existing layout path without sending it to the
old blocks. A block's local pixel offset belongs to its old source. Respect
explicit navigation, composition, restoration and real layout ownership.
Require the same behavior for a replacement with the same UTF-16 length and
different line breaks. Check both the new source and the rendered heading
after the layout settles.

### Native history

AppKit replays registered character edits without calling the paste entry
point. Retain native undo grouping, text and selection. A Redo of a growing
insertion can use the same synchronous reveal as a paste when the same
mounted editor still owns the caret. Do not infer a paste from a localized
action name. A newer source jump inside a Redo callback must also win. In
the failing mounted control, a jump to zero left offset 160,879 at the top.
Check the binding, editor, selection and insertion geometry after paste,
typing, both undos and both redos. Verify a live jump separately and repeat
the original steps with keyboard shortcuts on the ordinary Release window.

### First frame and jump checks

On the real EditorView mount, enabling scroll past end before the first
nonzero frame sometimes displaced the insertion after Paste, typing or Undo.
The trace showed a 541-point shift in a 541-point window. The text container
adds the view height to its vertical inset with this option. Refresh that
configured inset at the real height before the native insertion reveal.
The app's standard document editor disables the option. Exercise both paths.
An initial version introduced the inset on a manually attached view. It
moved both test jumps to 180.5 instead of the top. Limit the refresh to a
previously configured attachment and check command ownership after layout.

The combined Debug test host passed 38 tests in three suites with no skips
on source tree `2dc729542628c756e0d031169fe4b6dc86b463f9`. The eight new
cases cover the original selection, a moved selection, a newer jump during
Redo, the overscrolling mount, a short prior document, a blank one, changed
line breaks at the same length and a different block structure at the same
line count. Check the old displayed frame first. Verify the rendered
replacement headings in addition to the source position. This does not
measure arbitrary reading offsets within an oversized replacement block.

### Last-row paint in the styled window

On the same split-window keyboard sequence the proposed Release app
(`2dc72954` tree) kept the original Paste and Redo visible. Undo of typing
clipped the last row three times. In the first case the 19.2-point
insertion extended to y 688.06 with an editor bottom at 677. Reading the
scroll bar alone missed this failure.

In the application window test, jump to the end of wrapped Markdown and
type one character. The baseline document frame decreased by one line
while the insertion stayed at the same height. Undo returned the old frame
but left the clip too high. This happened with and without a trailing CRLF.
The viewport painter already guards this interval on sources that exceed
the whole-document measurement threshold. Measured documents can also
lose their last line here. Extend the same ownership to a visible end
insertion inside a painted edit, retaining all the revision, selection,
focus, composition, viewport and lifetime checks. No new deferred scroll.

At `70804de0` the ordinary Release app passed the original 14 checkpoints
at 1,024 × 687. Clipboard bytes, selection, complete caret geometry, the
tail marker, both scroll bars, the clean return and disk bytes agreed.
The first wider Debug run also exposed a test assumption. A reused large-file
test expected the previous frame height exactly. A measured document can
legitimately require a taller height from live layout. Keep the original
large-file assertion. Exercise measured cancellation separately by checking
that a superseding navigation revokes the pending redraw and releases its
height constraint. In that run the first jump on a document without a final
newline also clipped the insertion before typing. Keep that failure distinct
from the edit and check the rendered row after highlighting settles.

### Resize during a redraw

The initial layout check now waits for the actual highlight session and
its coverage check as well as Preview and the frame update. It passed
on the unchanged product code in the separate run. The timing of the
first jump failure was not instrumented. Its cause remains unassigned.

Independent review identified a second overlap. Shrinking the viewport
from 541 to 507 points at the last insertion worked without a redraw in
flight. Holding a redraw over that same change left the bottom at
178,047.5 under an insertion ending at 178,067.26. The resize waited for
the redraw while the redraw required the old bounds. Transfer a current
insertion to the height-only resize before tiling. Preserve the existing
navigation and selection guards and abandon that transfer if another
redraw starts during layout.

Focused independent source review covered live line selection, old
Preview positions, native history and first-window insets, final-row
paint and resize ownership. The reviewers rechecked the changed paths
after the reported interactions were addressed. The execution evidence
comes from the disposable Mac.

### Editor reports across a transaction

One mounted Debug run on tree `241093c0` missed the five-second wait
for the replacement Preview. The diagnostic captured the new revision and
17,100 published bytes. It did not timestamp the map becoming ready.
On an instrumented run the four 900-heading layouts had their new maps in
1.07 to 1.14 seconds. All four then showed the matching rendered headings.
The instrumented observation allowed extra time and is diagnostic only.
The committed wait stays at five seconds. The cause of the first timeout
is still unknown.

A cold review led to two more failures in a real split window. The first
test had checked the correct heading after an equal-length replacement.
Short headings hid a 400-point offset inherited from the previous paragraph.
An editor report at a different line within that paragraph can be suppressed
as an echo. Preserve echo suppression but drop the old offset when the line
changes after the Preview request. The controller test also verifies a
replacement that retains a single tall block and the same line count.

Select words in sections 50 and 232, then scroll to section 120 without
moving the selection. Replacing the two words brought the editor back to
line 87. Preview stayed on line 227. Both an equal-length edit and a shorter
edit failed. The editing guard suppressed an intermediate move and the
last reveal of the primary selection alike. Undo and Redo were already
correct in this test. Retain their source, selection and rendered heading
checks. A first repair passed 42 tests in three suites.

The first version also reported a position for an edit that did not
scroll. In a mounted 122-line block this dropped the 115.88-point offset
the reader had selected in Preview. The coordinator now records clip
notifications during editing. After all replacements and history writes,
report a settled position only if the clip notified the same coordinator,
the replacement generation still belongs to the edit and the active
selection and responder match. No new timer, deferred reveal or history
operation is involved.

The independent follow-up reviewed the stationary clip. The Debug host
passed 43 tests in three suites on tree `d332624d`. The ordinary Release
window then missed two of 14 observations. After Redo the correct text and
selection returned, but the insertion was at y = 685.86–705.06 and the
pane ended at 677. It was still clipped at the delayed check. Preview
showed the tail. Seven instrumented Redos passed, including four after
zooming from a smaller window. They cannot establish the order on the
first failing run.

A mounted regression makes the last paragraph temporarily lose two rows
of height during layout. AppKit constrains the clip when the frame shrinks
and leaves it there when the height returns. With a status row appearing
afterwards, the last insertion ended at 177,271.76 while the pane ended
at 177,213.50 in both failing runs. A first fix passed that order. Two more
controls failed when the status row appeared first or a partial insertion
had needed correction in the original command.

Preserve the measured, visible end of a single wrapped insertion through
the temporary contraction. Capture it after the command corrects the
scroll. A height correction may take it over only at its own destination.
The height constraint cannot grow a frame. It expires at the next height
check and requires the same editor, content, selection and width. The
viewport must also match, subject to the growth check below. An explicit
jump to the start during this sequence still wins.

The first correction for the status row still missed the case that started
partly clipped. A local layout probe found that the frame grew from
177,262.80 to 177,294.50 points. AppKit moved the clip down to the new
end before the temporary contraction. An independently suggested case
also failed when the status row disappeared, the document contracted and
recovered, then the status row returned. Keep the insertion visible as the
document grows only when a same-sized clip has moved down with it to the
new end. Recheck the original height-only transition against the actual
bounds after tiling. Keep the jump-away control. The probe is excluded
from the product and tests.

In the expansion and return case the first repair kept the clip from
moving up during the temporary shrink. The insertion nevertheless moved
down again as the last paragraph settled. It ended at 177,285.51 in a
pane ending at 177,269. The pending insertion now receives one final
measurement in the existing height pass. Only the same visible-end
request, editor, view, selection and position may complete it. Jumping
to the start and scrolling the clip directly both supersede that check.
This adds no timer and does not move the reader after ordinary typing.

During review, a mounted constraint callback rescheduled the existing
height pass. The cancelled pass discarded the pending insertion. Its
successor left the row five points below the clip. The cancelled pass
now leaves a valid request with its successor and checks cancellation
before applying any pending file reload. The independent recheck covered
both resize orders and cancellation.

The combined Debug host passed 45 tests in three suites with no skips, using
the original five-second layout check. The ordinary Release app on
integration tree `ec863f2e0c02e070f2b94d8d7931079ac2734464` (executable SHA-256
`ca3821d4f9715b683e73454a19c1d9d8964d95f2f8756c97fd309a22aba8bf5e`)
also passed the 14-step Paste and native history sequence twice.
One window opened at 900 × 652 points and was enlarged. The other opened
at the target size. Both measured 1,024 × 687 points and the initial
editor pane was 438 × 541.
The status bar left 524 points of editor height after Paste. At each
return to the end the full insertion fit inside the editor, both panes
showed the end and the text and selection agreed. The small source file
was unchanged after undoing the whole edit and quitting. Both hosts ran
in the disposable macOS guest. The installed signed build is unchanged.

## Waiting for the Welcome session to reach disk

The first combined Debug run on tree
`0b47650a246ad1e99ab6c67c2eec444fbff80922` passed 313 of 314 tests.
After a user opened a new tab with Welcome visible, the test reopened
a session without the new draft. The separate Quit case passed.
[The original result](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8226632310)
remains on the issue.

The test awaited two tasks. Restoring an old draft can replace the
first scheduled save. Observing a restored file can replace another.
Both focused autosave cases read the old two-tab session. The case
with a hook after writing recovery read that session before the hook
even fired. This demonstrates an early read. The original run did
not record which event replaced the task.

The test now follows the saves the coordinator actually schedules
within one five-second budget. It does not write the session or retry
a failed write. The extra case replaces a live writer after it saves
recovery and requires cancellation and a distinct successor. Before
opening a second store, both paths check the three records, the new
draft's ID and recovery epoch and the exact recovered UTF-8 bytes.
Relaunch must still restore each draft once and preserve the clean
file. These checks change only the test. They do not establish a
missing write in the signed app.

## Direct navigation to the last character

A direct, nonanimated jump in a document ending in a character
does not restore a pasted selection and has no final empty line.
It can therefore miss both existing protections. The first broad
[Release test](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-8223147037)
clipped 11.055 points from the insertion after the jump, typing and
Undo. The text and selection matched. This was one failure in 211
tests, on tree `9106722aab0db95ad2f3461cb2494e42c56562ea`.
The same case passed in the 315-test Debug run.

A separate optimized trace on the same split-window sequence showed
the first cut *before* typing. The jump exposed the bottom of the
insertion at 178048.055 with a clip ending at 178056. A height change
from 178056 to 178036.855 pulled that bound back to 178037 before the
height pass. Undo recovered the frame but left the clip at 178037.
The trailing CRLF control stayed visible throughout.

Keep ownership with the existing source reveal and its mounted scroll
view. Record only a single, fully visible end insertion in a focused,
wrapped editor. During a same-width contraction the frame setter may
protect that measured row. Never seek into the text, grow the document,
retain a previous document height or schedule another scroll. A new edit,
selection, navigation, attachment, changed layout settings or language
must supersede the measurement. A user who scrolls away must stay there.
Preserve the separate rules for native Paste, Redo and empty lines.

Exercise a last-paragraph style change and temporary contraction on
both sides of the existing height pass. Verify ordinary navigation, a
newer jump and direct clip movement. Check text, selection, geometry,
loss of ownership and a real shrink. Repeat the original split-window
sequence with the current parser and syntax presentation.

The first [hosted bundle link](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8227684640)
also failed because the app test materialised the internal Neon token
type. Keep the exact coverage and nonempty token check in Highlighting.
The app test can read its Boolean result. The separately linked app
test bundle must build without a new package dependency.

## Native Undo and the visible paragraphs after Redo

The combined Debug package run at tree
`b29d32cb0de04747ff366261f140b51298ae42dd` reported five failures in
two tests. The app host had passed all four Paste history cases in both
configurations. In the package process the text view remained the first
responder, but the application was inactive and its window was not key.
After Undo restored all 72 UTF-16 units, the range was {72, 0} immediately
and after the height pass. The app host restored {0, 72}. A trace which
continued past this difference also showed a Redo problem. Moving the
selection to zero before Redo left the insertion at 161332 and the clip
at the start. Moving the selection before Redo must not be confused with
new navigation *during* Redo.

Keep single-selection history with AppKit. Check the exact initial range.
For an inactive process compare the restoration with the same Paste,
typing and two Undos in a plain native text view. Keep the complete
selection requirement in the foreground, exercise an explicit original
selection as well as both endpoint moves, and preserve all editor, binding
and geometry checks. For a growing replay, the text replaced by the
registered command need not be the current selection. Observe the end of
the actual character change during that command only. Require a matching
final insertion, the same attachment and first responder, and no newer
request. Do not turn a move before Redo into a delayed scroll. Preserve
the existing suffix check for direct Paste, composition exclusions,
multi-selection ownership and the priority of navigation during Redo.

In the 1 MiB oracle, the first four anchor checks passed. Redo refreshed
the configured vertical inset from 8 to 328 in a 320-point window. The
tail line was on screen at y 333947 within 333800–334120. Both viewport
queries lost the range and a fresh layout did not recover it. Translating
the clip into text-container coordinates gave {1049095, 754}. Applying
the configured inset at first layout reproduced the failure on the first
jump. Disabling scrolling past the end as a control passed all six checks.

Use the same vertical coordinate space as the layout fragments in both
the measured and point-based highlight queries. Exclude padding, keep
the edit and clip ownership checks and admission limit, and require actual
fragment coverage. Do not change saved reading anchors or force whole-file
layout. Check measured insertion geometry against paragraph coverage on
a real mount and re-run the independent lifecycle and paint comparisons.
Keep the application's ordinary viewport configuration and the package
option on separate paths.

### What the mounted controls established

The inactive helper matched a plain TextKit view in all four original
cases. Keeping the foreground requirement and adding both explicit
selection endpoints exposed a missing Redo correction after a move to
zero. It left the final insertion near y 178048 in a window displaying
0–541. Replacing the prefix of a document with an untouched Unicode
suffix reproduced the same error before reaching the end of the file.
Both immediate and settled positions failed. The new scope uses the
last growing character edit, subject to the existing window, selection,
attachment and newer navigation checks.

The origin correction let the independent highlight check complete all
six stages, including composition. That first run passed 58 of 59 tests.
Its remaining case compared the bottom of the view one point below a
raw fragment at 76861.97 with the start of the actual line at 76869.97.
The line was still seven points outside the clip. Keep all four original
TextKit boundary probes. Separately require the measured insertion and
the fragment in the clip to agree, and recheck the same four distances
in the actual window. A bounds callback also let a detached editor return
{0, 68} to a short-document lookup. Recheck the clip, bounds, owner and
edit revision when the measurement finishes.

The next combined Debug run passed 52 tests in four suites in the private
Mac, including all six Paste variants, the retained suffix, the interrupted
measurement, both lower-edge comparisons and the 1 MiB lifecycle control.
The full selection and the painted token checks remain required. Neither
the separate 50 ms goal nor the historical parser assertion is resolved
by this run.

A separate counter on the same source showed a point fallback on the
first tail request with the 328-point origin. After explicit viewport
layout, queries at 1049801, 524900 and zero used the measured paragraphs
without fallback. All four answers matched the point lookup. This was
a diagnostic observation on the private Mac, not a latency measurement.

### A long paragraph before the edit

The window should show a paragraph made of many short lines promptly.
In the [hosted Debug suite](https://github.com/Joncallim/mostlytext/actions/runs/52841338323/job/163575506179)
the 1,800-line case missed its initial five-second check. Parsing had
published revision 2 and 17,100 bytes when the test reported the problem.
The edit had not happened. The other three cases reached section 804.
Keep that failure separate from the earlier wait after replacement.

On the disposable Mac, two equal-size paragraphs with 900 and 1,800
lines spent 0.63 and 3.15 seconds in the layout call. In a separate
sample, 140 of the 176 initial wait stacks from layout included
SwiftUI replacing line break modes in attributed text. Per-run source
coordinates meant that hundreds of otherwise identical sets of
attributes had distinct values. An isolated text view with all 3,599
runs took 671 and 318 ms with those coordinates, and 48 ms without
them. Its measured height was 4,128 points in each case. This identifies
expensive work on the same input. There was no stack sample on the
hosted runner.

Keep original positions through every link, image and equation check.
Only the display copy that enters Textual can drop the Markdown parser's
line and column metadata. The editor, export, parsed source, hit targets,
attachment identifiers and reference permissions must remain unchanged.
Do not drop attributes early, normalize line breaks or introduce another
parse. Preserve literal fallback on refusal. Compare the display copy
against the original attributed result with that one key removed, for
pending and prepared paragraphs, styled text, equations, permitted and
refused references. Check rendered heights, selection and the actual
jump, keeping all four inputs and the original deadlines.

Two links or images can use one destination and still mean two items.
The pinned Textual loader takes one image and label per attributed run.
Its copy formatter also walks these runs. Removing a coordinate can
join otherwise identical neighbors. Exercise both on the actual parser
and keep the original result if run boundaries would be lost. Preserve
the same text, label order, count and destination.

The first display change produced one label (“leftright”) for both
adjacent links and adjacent images. The mounted loader also received a
single label instead of “left” and “right”. Removing a single key can
coalesce neighbors. Compare the resulting run count before using the
display copy and use the original attributed content on any change.
This also preserves the boundaries of other equal neighboring spans.

## Preparing many blocks without a long pause

A 1 MB edit missed the 150 ms model target in an active window on the
combined development tree `0c0e2875fe1e9a22ae40551ece333eb8225a9756`.
Publication took 126.51 ms and preparing Preview took another 31.20 ms.
Keep the measured 157.71 ms. Five other copies of this edit finished
inside the limit. A separate launch of the package under the guest
service took 234.60 ms and a normal macOS test launch took 187.95 ms.
A clock-only control showed that the service could delay even a 16 ms
wait to 153 ms. Test the active app directly and keep service timings
separate. Do not change the quiet interval, the timer or the test.

At this scale each top-level block already has all the information
needed to prepare it independently. In a seven-round comparison on
the six-core guest, four ordered groups reduced median preparation
from 17.64 to 6.53 ms. All 26,814 IDs, exact source slices, positions
and anchors matched. A separate ASCII-only algorithm adds a second
coordinate path for a smaller gain. Use the original UTF-16 slicer for
every group.

Keep the existing synchronous model boundary. Slice immutable ranges
in document order. Below 4,096 blocks use one pass. For larger groups
use at most four concurrent iterations, with at most 32,768 blocks in
one batch to bound temporary results. Each iteration prepares its own
array and publishes it once into its numbered slot. Join the completed
arrays in index order before returning. Never hold the lock while
slicing. No background work can outlive the call. Preserve the whole
source check, anchor and code permissions, hashing, oversize limits,
line endings and mismatch fallback. Do not retain previous documents.

Check the awkward sizes at chunk boundaries, an uneven tail, composed
and decomposed text, surrogate pairs, CRLF and rejected source binding.
Exercise the unchanged time limit, both test configurations, keyboard
and tab actions on the combined tree. Check for added memory pressure
on the larger sample. Report any further miss, including the first run.
These measurements end at the model. They cannot certify screen paint.
