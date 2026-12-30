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
