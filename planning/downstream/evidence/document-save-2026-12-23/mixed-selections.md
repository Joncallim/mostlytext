# The next edit after Find or an external reload

Tested on 24 December 2026 UTC in a disposable Apple silicon guest on
macOS 26.6.2 (25G83). The build Mac used Xcode 26.6 (17F113), the
checked-in package resolution and Swift Testing 1902. The foreground
Release harness mounts production editors, Preview panes, file and
session owners with a private test entry point. Package runs use the
owned SwiftPM helper and serial execution. Release package tests use
`-Xswiftc -enable-testing`. None of these runs use the owner's data.

## Why the original checks passed

A Find transaction correctly identified the second of two matches. That
test did not type into the editor after leaving Find. A normal external
reload correctly restored the primary selection. The pending position
from a Preview gesture could take a different path. Two independent
reviews of combined tree `efc1c867c889556aab8d165e6a0cfdbebe1412ce`
identified these gaps.

## What failed

* Open Find with the first `cat` in `cat xxx cat` selected. Dismiss it.
  Select both occurrences with the second primary. Open Find again,
  verify that AppKit displays just the second, close Find and type
  `x` in the focused editor. The result was `x xxx x`. The first word
  had remained in the edit cache. The single-selection control and
  Undo succeeded.
* In a two-pane document, select the opening two characters and section
  40, with section 40 primary. Hide the editor, navigate to section 80 in
  Preview, and append text by atomic replacement. The selection used
  for the session and the one restored in the editor were {0, 2}. The
  correct primary was {763, 12}. Disk content, the clean state and
  section 80 all survived.

The [first report](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8019387627)
retains the earlier harness compilation failure. The local copy list
missed the new test file SourceRevealScrollView.swift. With that input
included, the two methods reported five issues in 43.307 s at combined
tree `6e8b98c42fc9b36ae26eac6a512d9ab0dc49a5e9`. The original
regressions are in [bebfd649](https://github.com/Joncallim/mostlytext/commit/bebfd6497fa5d4361b14119dc7e07091f2b615f3).

At [3e9797b4](https://github.com/Joncallim/mostlytext/commit/3e9797b4c813b1d624342a0b3f362767e4d1c291)
the Debug package separately checked direct assignment, immediate
navigation and animated navigation, each with another word or a bare
caret. All six left a second target. For the bare caret, typing changed
the example to `xcat xxx x`. The initial scroll without a selection
change intentionally preserved all targets. The method reported 12 issues.

## What changed

[3e0fa15d](https://github.com/Joncallim/mostlytext/commit/3e0fa15dd6a3d8fa1148b8516badf589a6f78abf)
clears the plural selection before a deliberate single selection. It
leaves the requesting navigation in charge of scrolling and completion.
When a current Preview request is consumed for a replacement, the
editor takes the primary before discarding the old content. The native
range still validates the request. Revision, marked text and source
anchor guards stay in force.

The Debug package passed all six cases, then 999 methods in 112 editor
suites in 51.897 s. On the combined tree
`4e3d5aa875371bccfacc4c70aee3c2686e029142`, including #483, an
overlapping Release package selection passed 83 methods in 3.506 s.
The [foreground rerun](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8019494421)
passed all 13 parameters of
`splitPreviewRestoresTheEditorsVisibleSection` and
`reopeningFindPrefersANewPrimarySelection` in 41.650 s. These covered
exact editor and disk bytes, the section in both panes and the next
keystroke followed by Undo. An independent review confirmed the repair
and requested the additional checks below.

## Which targets are visible after Select All Matches

The regular expression `(?=zero)|cat` can select both a caret and a word.
AppKit reported both ranges in one case even though the word was invisible
on screen. With two carets and a word it reported only the primary. The
model still replaced every target. A plain click inside the primary
could leave those targets active.

### Controls and first failures

Offscreen drawing initially showed zero changed pixels for the word, even
after the first repair in `691f26f0`. A separate native word control also
showed zero offscreen. AppKit can composite the native selection outside
the bitmap. Synthetic mouse events did not give a reliable end-to-end
test either. One trial exited without a test summary. Another selected
a paragraph instead of the intended caret. These attempts remain
inconclusive.

With two carets and one word, the view could be required to report only
a single insertion. The test compared the word against the same two
carets without the word. At `8a1cc5ed` the test failed with zero changed
pixels when the drawing change was temporarily removed. Restoring the
checked-in drawing change passed the test, including typing and Undo.
An additional screen test covered both mixed cases.

### Foreground test

Use a 2× guest display at 2048 × 1536 pixels. Put the caret between
`ze` and `ro` in `zero cat top dog`. Compare the same 1,692 interior
pixels over `cat` with the insertion-only control for that run. Count a
pixel if any 8-bit RGB channel changes by more than 10. Use an ordinary
mouse click at that caret in the active guest. Check the native range,
call `insertText` with `x` in the mounted editor, compare all text, then
Undo. The pointer event came from the guest display. The text input was
a direct editor call.

| Selected targets | [Before](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8019888766) | [After](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8019961128) |
|---|---:|---:|
| Native word only | 1,510 | 1,510 |
| Caret and word | 0 | 1,489 |
| Two carets and word | 0 | 1,488 |
| Two carets only | 0 | 0 |

The first foreground run at local tree
`2cdd2f669d68651987c0cca51e86d40bc06f8e7c` produced
`zexro x top dog`, `zexro x txop dog` and `zexro cat txop dog` after
the click. Undo succeeded. The method reported six failed assertions in
16.290 s.

[4b30cae9](https://github.com/Joncallim/mostlytext/commit/4b30cae905c254281e377c94850f5b3a32ab543c)
assigns AppKit the primary for any multiple selection containing a
caret. The editor draws the missing selections and clears their edit
targets before an unmodified click. Word-only sets, modified gestures
and composition keep their existing handlers. All three next edits
produced `zexro cat top dog` and Undo restored the source at combined
tree `0789a48335a01207f9aa4771af3ac0675091ad61` in 19.732 s.

## Partial repaints

Review found two more cases at
[feab9ecd](https://github.com/Joncallim/mostlytext/commit/feab9ecd5b2751e1911aff929ea6de48297fa267).

* The selected word changed zero pixels on a partly clipped first row
  and in an unwrapped paragraph with 65,536 trailing letters.
* A one-pixel-high strip on the first row requested selection segments
  for all 8 or 8,192 words in a wrapped paragraph. Native word rectangles
  identified only four intersecting matches in either fixture.

[6c6998ba](https://github.com/Joncallim/mostlytext/commit/6c6998ba8a5c442a882966202f96d76cb417ff0a)
uses damaged visual rows and sorted range endpoints to find the matching
spans. TextKit still supplies the painted segments. Both words became
visible and both fixtures requested only the four expected spans.
The first run reported six issues. The focused Debug rerun passed 35
methods in 3.888 s. Independent review confirmed both findings were
addressed. A single unwrapped row with many matches can still require
many calls. These counts measure segment requests, not time per
keystroke or the cost of the entire frame.

## Final combined checks in this pass

The tested branch commit was `6c6998ba8a5c442a882966202f96d76cb417ff0a`.
Its MacDown2 subtree was `4314932f2983c1e9f2acca2a41252a89bb3451ea`.
Merging the separate #483 head `eb7d8da4` locally produced tree
`3fd581aa4376e695b2aeb01b706bf4405d1af22d` with MacDown2 subtree
`cb32226b779492fd54e9b455a93a918a22b18a63`. It also includes the heads
of #480, #486, #487, #488, #489 and #490. The later inventory update
only corrects five source line references in planning.

The branch built both Debug test bundles with Xcode's
`build-for-testing`. This was a compile check. Its Debug package run
passed 1,003 tests in 112 editor suites in 54.751 s. The runner used
`--no-parallel --filter EditorCoreTests`. The following runs used the
combined Release source in the guest. Selections overlap.

| Combined check | Tests | Suites | Seconds |
|---|---:|---:|---:|
| Focused editor package | 70 | 6 | 4.305 |
| Performance controls | 16 | 4 | 2.289 |
| Editor, highlighting and themes, [first failure](qualification.md) | 1,349 | 186 | 278.726 |
| Mounted pointer and text input | 1 | 1 | 14.116 |
| Layout and input with capture enabled | 33 | 4 | 20.000 |
| Selection, first save and rebinding | 9 | 8 | 6.899 |
| Session, startup and updates | 86 | 6 | 139.470 |
| External documents and close | 77 | 13 | 24.735 |
| Document commands, Undo and composition | 73 | 8 | 11.429 |
| Navigation with Reduce Motion enabled | 55 | 6 | 7.842 |
| Mounted editor, composition and migration | 47 | 5 | 11.516 |
| Full-size Markdown and paged Preview | 1 | 1 | 30.402 |

All rows except the identified first failure passed. The failed run
included 15 opt-in skips. The section-cache probe again emitted the
[known TextKit diagnostic](../viewport-reveal-2026-12-22/README.md).

The isolated pointer test produced the same pixel counts as the earlier
repair. The first broader layout selection included that private test
without supplying its capture directory. It failed its setup check in
a 10.622 s run. All four previously failing hosted app methods passed
in that run. Supplying the directory and doing the same real clicks in
the broader rerun gave 1,510 native, 1,488 and 1,486 mixed and zero
caret-only changed pixels. All three edits and Undo passed again. The
hosted test evidence and other first failures are recorded
[separately](selection-and-handoff.md).

The 100-caret insertion took 14.065 ms. Setup, full parse and query
took 231.251 ms for 1,000,008 UTF-8 bytes. The
100,000-path top-result check passed its 30 ms assertion. These
measurements have different boundaries from the 50 ms visible
highlighting target deferred to 1.0.1.

The separate Markdown fixture had 1,048,576 UTF-8 bytes and the same
number of UTF-16 units, with 24,962 blocks. SHA-256 was
`ab324bbbd9e042518abac16949cd8258ef3b6ca3b33c1fc2aeea057935216173`.
The first recognized viewport took 1.202 s. Replacement took 1.153 s.
The captured page showed Section 10000 after Go to Line 40000. A
visible edit appended `Test`. Undo restored the original capture
byte-for-byte. A separate capture showed the paragraph spanning the
page boundary. At peak 322 blocks were mounted.

The external and startup tests still logged Neon's unchanged-version
diagnostic after stale input. This does not establish the historical
read parameters in #19. The checks above use a test harness, with
no signed-candidate claim. The branch and combined source each passed
strict lint, formatting, 43 localization-tool tests, the resource and
string guards and both compliance modes. The selector suite passed 18
tests. See [local log digests](mixed-selections.sha256).

### Guest shutdown

The SwiftPM helper's single crash report matched the earlier failed
synthetic launch by process ID and timestamp. Its loader could not find
Testing.framework. That attempt ran no test. A disk-write diagnostic
reported no action taken. Both were saved along with 110 individual
input logs. The guest was shut down and deleted after the log hashes
were checked.

## Selection when undoing a line move

Undoing a line move must select the same text the reader originally
selected. Otherwise the next typed letter can replace the beginning of
a neighboring line. Redo must recover the selection at its new location.
This applies in both directions and with mixed line endings.

### Two separate failures on 26 December

In the [Xcode app run](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8086297636)
at `4ce6e622`, both examples observed an automatic group open without
seeing it close before the next input. They stopped before typing R.
The same test in an isolated foreground app passed on the later editor
branch. These observations do not establish why the hosts differed.

In the [ordinary keyboard run](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8086471422)
the move and R had distinct Undo steps. Both restored the exact bytes.
After the second Undo the selection nevertheless included y. In
`x\r\ny\nz` it spanned four UTF-16 units instead of three. In
`x\ny\r\nz` it spanned three instead of two. Typing Q in the
first example reduced the draft to `Q\nz`. Redo of the move in
the second example put a bare caret at 3 instead of selecting
`x\r\n` at 2. Keep both files as controls. Preserve the draft,
disk and saved cursor observations separately.

### Scope and proof

The line command knows both selections. AppKit replays the larger
text replacement involved in the swap. Keep that text history and
record the before and after ranges on the same document's existing
Undo manager. Apply only the selection that belongs to the completed
replay. A replacement document must discard the old selection along
with the old history. Do not retain an editor or copy a whole file.
Keep no-op moves, the application's grouping behavior and unrelated
commands unchanged.

Exercise two independent aspects of the same gesture.

* Use a real editor, writable binding and window under the package
  runner. Keep the production automatic grouping, one-second limit,
  observed opening and closure on that manager, synchronous move
  capture, first responder, editor identity and selection checks.
* Also use the mounted app editor. Give each simulated command its
  own explicit group on the test's manager to make the range regression
  reachable even in a nested host. Check the two Undos, both Redos,
  the binding, the line index and replacement by the next letter.
  This test cannot establish automatic closure. Use the package
  check and the real keyboard control for that.

Fail the regression before changing production behavior. Verify both
line endings, more than one cycle, moves in both directions, multiple
selections, document replacement and boundary no-ops. Check an
ordinary app through the keyboard and inspect exact draft bytes
before saving. Keep private signed acceptance separate.

### If the model changes during the command

A pending model replacement can reach the binding before the view.
It can also arrive while AppKit is processing the swap. The same
numeric range may be valid in both files and select unrelated text.
A bounds check cannot decide which document owns that range.

Before a move, check the binding against the last synchronized value
using the editor's existing replacement code. If that adopts a new
model, stop. During a transaction, a wholesale history reset cancels
the remaining edits, outgoing selection and any registration still
due. A rejected move must leave no history on the replacement. Check
both arrival orders with six UTF-16 units on each side, then type Q
and Undo it. All six replacement characters must survive. Also check a
second edit in the same group. On Redo the later edit must still own
the resulting caret.

### Results on the line commands

The first mounted app run at `3642038d` failed both tests with 18
assertions. The foreground editor repeated the keyboard result in
both LF/CRLF orders. The app test reached the next Q. The text,
binding and line index all showed the missing y. The isolated
package run at the same revision also failed. Its inactive window
left a caret at 5 after undoing typing, in place of the foreground
app's selection. An otherwise identical editor that had never moved
a line behaved the same on this typing step. Keep a comparison to
that control in the package test and an exact selected-range
assertion in the app.

The first multi-selection fixture at `ee5499ff` started its second
selection one unit too soon, on a line break. Selecting the named
letters placed it on the intended non-adjacent line. All four package
tests at `fd18c697` then failed with eleven wrong selection results,
including the primary of a pair of selections.

At `8a22e71c` the editor put the original and destination ranges
around the existing native text actions. The foreground app passed
all five tests. One of four package tests still failed. When the
move and an append shared one group, Redo restored the text but
left the moved range selected instead of the later insertion. The
first review also identified a binding change during the command.
At `2ab7cc53` both arrival orders left an unwanted history entry
and a selection on the new document. Typing Q deleted unrelated
letters there too.

A local trace showed that replaying an append alone in an inactive
window could leave the pre-existing selection at (3, 2) even after
all nine bytes were present. In the grouped case the selection
marker ran before the native append as intended. The text changed
again during Redo, with no separate text-change callback. The
revision advanced on final publication. The trace was diagnostic
only. It is absent from the app and the validation builds.

The repair checks the binding before a move. The editor's history
reset also invalidates any remaining part of an edit and its
selection if a replacement arrives during input. When an outer
group closes after an additional edit, it retains that edit's last
selection for Redo. Changing the selection alone does not qualify.
The manager retains ranges and a revision, with a weak link back to
the editor. The existing native actions still own all text changes.

At tree `c9093712877be199ba015952ab8f539b28034710` the serial
package checks passed 38 of 38 in both Debug (3.077 s) and Release
(47.411 s). These covered line history, mounted line transforms,
edit transactions and model replacement during composition. The
first Release composition test alone took 46.609 s. The foreground
Debug tests passed 54 of 54 in eight suites (8.935 s). Both changes
from the scoped review were rechecked. These are correctness runs,
not latency measurements.

The reviewer also asked whether continuing to type in the next
group could restore a stale insertion. At `4f6b97538668778c1977c028c51e315b7ce32250`
the test now continues typing in a second group without moving
the insertion. It checks every Undo, every Redo and the location
of the next Q, whether or not the system combined the typing.
The isolated Debug package passed all five line-history tests.
The foreground Release app passed all 54 methods in the same eight
suites in 8.516 s, including both forms of this additional check.
No product file changed between these runs and `15cbe430`.
The guest session file was checked before and after each app run.

Both foreground runs logged AppKit's
`NSTextLayoutManagerBreakOnNilContentManager` message during
`aCancelledCompositionOverASelectionLeavesTheLineIndexCorrect`.
That separate test passed. This is the previously observed layout
diagnostic. The log does not identify the historical read in #19.

The locked package builds used the repository resolution with
testing enabled. App runs used the same real editors and Swift
Testing entry point described above, serially, with these filters.

* Package, both configurations: `EditorLineMoveHistoryTests`,
  `EditorLineTransformsIntegrationTests`, `EditorEditTransactionTests`,
  `EditorCompositionModelReplacementTests`.
* Foreground: `EditorLineMoveHistoryTests`,
  `DocumentEditorFindNavigationTests`, the model replacement,
  host, state and sync composition suites, occurrence selection,
  selection cache, presented lines and marked lines.

| Raw log | SHA-256 |
| --- | --- |
| First foreground failure | `2e275a3a6c9a8717aa4fd69a5ca484a4ea07483074b4851e8f299e6d979fdee7` |
| Corrected package fixture before repair | `81419e9288fef495eb3edb00d77d75fcf0183b54079309f3ffc4ed8ae1cbec98` |
| Debug package, 38 | `6809dac5450319969ff67f83d9277b5788047a1167939cb1bb4103e78723e0aa` |
| Release package, 38 | `72ee5c7096bd2a5b2c32c61746d332047d51592529ca962a4dcaa9492c6da1bc` |
| Debug foreground, 54 | `d94e39dd7cf40d2811b6ac56634c3dc440053d6d7aa89aadc3804e99c4ea62a0` |
| Debug continued typing | `ff9bdfcb141cbb4126740192a8f6fa5b726ffd1026fb291005af623ffc60ca56` |
| Release foreground, 54 | `e9c3dc2ad09fb1b92078e7e2d8b08d4abc7edcbc34339e133def11e886b1a386` |

Ordinary and strict compliance reported zero unverified inputs.
The separate ordinary keyboard confirmation belongs with the
combined editor build. These scoped results do not qualify an
installer or explain the original hosted run-loop difference.
