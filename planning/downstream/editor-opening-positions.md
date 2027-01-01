# Where editing starts after opening a file or choosing a row

## Owner summary

A newly opened file should let you type where you are looking. A click
inside a heading or JSON value row should take you to that source. On
the private Mac, the first key went below the last visible page, and
clicking near either edge of a row selected it without navigating.
Set the initial insertion point once, before restoration. Give the
existing row action the space the list presents to the user. Avoid a
late reset, an unexpected jump from an arrow key, or interaction with
another row. Keep session data, file contents and permissions intact.

## Baseline and observations

This is a correction to the existing editor, session and Outline
contracts for [#17](https://github.com/Joncallim/mostlytext/issues/17)
and [#6](https://github.com/Joncallim/mostlytext/issues/6).
Start with main `52c2f2fb70d0162f7d69e0ef330e002ac03c049a`. The signed
control was 1.0.0 (9) from `c7e2e0fc`. Its creation path and both
Outline row actions are still present. Native tabs each own an editor.
Showing a row as selected has never implied activating it with the
keyboard. The assumption that an actionable cell fills the visible
row needs checking separately.

* Open a document containing `# Letter 01`, an empty line, then
  `Row 001 in letter 01.  ` through `Row 316 in letter 01.  `, each
  with two trailing spaces and a line feed. The title and first lines
  are visible. All ten numbered variants (01 to 10) reported a focused
  insertion point at 7,597 UTF-16 units, the end. In the first, typing
  z matched the exact digest of the original bytes followed by z.
  Cancel kept it. Undo restored all the bytes. The separate dirty-title
  problem after Undo belongs to [#500](https://github.com/Joncallim/mostlytext/pull/500).
* In split view the 40-point Markdown row started at y = 325. At x = 65
  the clicks at y = 334 and 359 selected the row without selecting the
  heading. Return or a click at 344 selected 17 units at 196,563.
  Its label was only 19 points high. Repeat for a JSON string value,
  with a 40-point row from y = 485. Clicks at 491 and 518 missed the
  value. Return and 505 selected the same eight units. These are
  observations at one window size, never constants for layout or tests.

## Ownership and failure rules

1. Constructing an `EditorTextSystem` installs its source in an empty
   native text view. That replacement can leave the point at the end.
   Test this before changing the constructor. A new system owns its
   default only until a command or explicit position is applied.
   Choose zero synchronously on the main actor before handing the
   instance to the store. Do not do this on mount, focus, reload, or
   every call to `setText`. Store hits keep their selection. Restored
   cursor, selection and scroll, a file jump and a later user edit all
   have priority. No additional document walk, timer or undo action.
2. In `OutlineRowView` and `JSONOutlineRowView`, let the existing tap
   occupy the row's proposed area. Keep list selection, current heading,
   Return and disclosure distinct. Prefer shared native layout over a
   screen coordinate or a new event monitor. Do not navigate from the
   list's selection setter. Preserve the revision captured by the row,
   source equality checks, marked text protection and page limits.
   A stale row must remain harmless. Do not change the data model,
   regenerate all headings or add a second parser.
3. Ordinary scrolling maps the editor's top visible line into its
   Preview block. Command-Down on a very long paragraph still needs
   a separate check at the document boundary. Do not substitute a
   forced selection, a per-line search, or an estimated height for
   that evidence. Keep explicit heading jumps separate.

There is no new dependency, stored preference, permission, external
input, menu or translation. Use native focus and the existing reading
and accessibility order. No data leaves the app. Rendering and export
of authored bytes stay unchanged.

## Acceptance

First require a first-key failure through a mounted editor and verify
the constructor independently of file I/O. Cover blank and nonempty
content, a non-BMP character, combining marks and mixed line endings.
Check that explicit selections survive reuse. With the existing macOS
test host exercise actual Markdown and JSON rows, including Return and
the two sides of a row. Derive points from current table geometry.
A row-selection change alone is insufficient. Verify the exact source
range and unchanged bytes. Stop and revise the approach if sizing or
input delivery cannot be demonstrated with a mounted control.

Run the relevant app tests and the locked EditorCore, OutlineUI and
Workspace selections with serial native tests on the isolated Mac.
Verify in the ordinary app too. Reopen multiple files, exercise duplicate
opens, Command-1 through Command-9, Control-Tab, Cancel, Undo, the first
edit and the remembered selections in split, editor-only and Preview-only
layouts. Relaunch with one clean file missing. Compare saved offsets,
visible content and disk bytes. Keep first failures and track hosted
checks, the next signed run and release approval separately.

## When a wrap changes just before an offscreen jump

The combined Debug package run on the development Mac exposed a second
assumption. After inserting a long prefix, a request from Preview or
from a multi-selection can need the new layout immediately. The previous
caret at the end had incidentally kept the last paragraph available.
Moving it to the start exposed a real miss. A test of syntax colouring
found it before it could even check the final colour.

Keep `MarkdownViewportPainterTests.editBeforePaintedViewportClearsShiftedOffscreenAttributes`
intact. It was the sole failure in 1,868 tests and also failed alone.
The fixture inserts 800 x characters at offset 3. The new target starts
at 2,991. In three runs the mounted editor stopped at 2,883, both
immediately and after parsing. Removing the painter before the edit
still missed the last span. Moving the caret there after the edit
did not help. Starting it at the end did, as did completing layout
before the reveal. This is separate from the heading jump and is not
evidence of a parser crash.

Keep ownership in the existing synchronous source reveal. Test the
smallest layout operation that resolves the current wrapped paragraphs
before the destination is read. Preserve the large-document relocation
and the existing selection, focus, marked-text, revision and attachment
guards. Check ownership after operations that can cause callbacks. A
newer navigation must always win. Do not force layout of all paragraphs,
introduce a timer, impose extra work on ordinary typing, or change
the cursor to make a scroll work. Verify with a mounted editor without
the painter, with the original painter test, and with both selection
history and Preview in the combined build. Compare the exact source,
selection and visible range against the result of the requested edit.

## How to repeat the check

The test-only projection on the prior implementation reproduced the
constructor and first-key faults, plus four missed activations in the
mounted native list. The centre of each label worked. The tests on
`81fbff21` also start with an unselected heading or JSON value. An
arrow key should only move the list selection. Return or a click
should navigate and select the exact source.

* In Debug, run `OutlineActionOwnershipTests` with the session,
  navigation, Outline and tab tests. The isolated macOS 26.6.2 host
  passed 83 tests in eight suites in 166.193 seconds. The first host
  preparation lacked local parser checkouts. Restoring the pinned
  revisions allowed the tests to start.
* On the combined development source (app directory Git tree
  `7758520616ac69bfb04c26c84bd59d97a5896f94`), 115 mounted Release
  tests in 13 suites passed in 253.930 seconds. The separate ordinary
  Release build had no test driver. Its embedded and separately built
  command-line tools matched byte for byte.
* For an edit followed immediately by a source jump, run
  `EditorOpeningPositionTests` and `MarkdownViewportPainterTests`
  with the scrolling, jump and selection history tests. Display the
  first paragraph, replace text at offset 3 while the insertion point
  remains at 0, then jump to the last bold span. Compare with typing
  at offset 3. This distinction matters. Without an initial layout
  the old editor could pass without exercising the stale line wraps.
* At `282c5370`, the new test was in place. On its combined build
  both tests failed. The new test found none of the 12 requested
  units visible. Measuring only the new frame height or the target
  paragraph did not fix the miss. Finishing pending layout on the
  mounted text view did. The caller checks the request again
  before changing the scroll position in each version. The large-document path
  still uses the existing paragraph relocation.
* The scroll change in `c97872ba` passed all 66 focused tests in
  seven suites (21.553 seconds) with the branch dependencies. With
  the other proposed changes the same selection passed 73 tests in
  seven suites (26.423 seconds). The original painter test and the
  new test passed in both. See [the preserved comparisons](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8210864993).
* On the combined package tree
  `28591ada7b9aa4caca351975aeed19929afa8043`,
  the serial EditorCore, OutlineUI, Workspace, Highlighting and
  TextSearch selections reported 1,869 tests across 265 suites in
  each configuration. Debug passed in 525.509 seconds with 16
  skips. Release passed in 354.874 seconds with 15 skips. The
  package string lookup scan passed separately in each mode with
  the same binaries. The other optional benchmarks have their own
  settings. A skipped method cannot establish a performance result.

In the ordinary build with the first two fixes, all ten numbered
files opened with the insertion point at zero. The first z appeared at the start. Cancel kept it.
Undo restored the original digest and clean window title. Opening the
same file twice did not add tabs. Command-1 through Command-8 selected
the matching tabs, Command-9 selected the last, and Control-Tab wrapped
in each direction. Direct file opening on a new profile left Welcome
for the next launch. Dismissing it and declining automatic updates
exposed the restored session.

The saved order, active tab, source hashes and offsets survived
relaunch. The three 23-unit selections at 1,645, 2,485 and 1,141
survived split, editor-only and Preview-only layouts. Eight screenshot
regions matched, including a restart with one clean file missing.
Showing the hidden editor again kept its exact selection, with a
3.4-point change in its vertical position. All ten test files matched
the originals after returning the missing file.

The upper edge, lower edge, centre and Return each selected the same
17 units at 196,563 for the heading and eight at 63 for the JSON
value. The arrows alone left the earlier editor selections intact.
Collapsing and expanding an array behaved as on build 9. On the
196,581-unit example the last heading was visible in both panes after
each explicit jump. Command-Down alone left Preview 432.5 points
earlier in a 526-point viewport. The editor's first visible line
was in the preceding paragraph. Ordinary scrolling targets that
block and can leave the final heading off screen. Use an explicit
jump to check heading placement. Repeat on the next signed app.

## Delayed navigation and the next keystroke

The [first hosted run of the JSON and navigation changes](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8227964221)
missed the start of the test's own queue blocker. No file request
had been issued. A two-second race to start a helper task tests
runner availability instead of the user's interaction.

Run the arrangement inside the first operation for the same file.
Wait up to the existing two seconds for the real Recent Files or
Preview request to enqueue, choose the newer tab and confirm keyboard
focus before returning. Drain the pending request even if that choice
fails. Verify the actual keystroke, original document, disk bytes
and a later requested focus change for all four combinations of
entry point and existing or new editor.

Delaying only the test's first operation beyond two seconds isolates
the setup dependency. A controlled delay cannot tell us what delayed
the hosted job. Keep the original failure and repeat the normal
suite on the new head. No production timeout or open path changes.

## Clicking near the top or bottom of an Outline row (#17)

A click three points inside a heading should open that heading. Signed
build 10 selected Harbour Marker in the sidebar while the editor and
Preview still showed Orchard Index. The row and cell both ran from
y = 256 to 288. Clicks at 259 and 285 missed. Clicks at 261, 283
and the centre worked. Down Arrow moved the list selection only.
Return selected the expected 17 units at 196,563. Keep the earlier
40-point results above. The previous mounted tests used 18% and 82%
of each row, almost six points in from either edge on a 32-point row.

At `4d670c61`, the shared `OutlineRowLabel` fills the height offered by
SwiftUI. The list can reserve space above and below it for selection
alone. First reproduce the missed jump with real mouse events at
three points from each edge of a visible table row. Measure the row
independently of the inner label. Check both Markdown and JSON, the
selected row and a first click from another row. Keep the previous
points and centre as controls. Require the exact source selection,
unchanged text, clean document and unchanged Undo.

The first mounted run on the unchanged app missed all eight title
cases at three points and all six disclosure cases there. The other
17 cases passed, including the arrow and Return checks. The title
failures occurred after the native list had selected the correct row.

Give the title and disclosure at least 32 points of height and let
both fill taller rows. Remove only the vertical list insets on those
entries. Keep the native row spacing, horizontal indentation
and the separate disclosure button. Apply the same layout to the JSON
Preview list. A click at the top or bottom of the arrow must collapse
the parent without selecting its source. Test the adjacent title too.
Keep native arrow keys for row selection and Return for activation.
Do not add a second gesture or trigger navigation from selection changes.
The ownership, revision and page limits above remain in force.

Repeat the same mounted cases after the change. Check both panes on
the original split document in the ordinary app and the next signed
build. Verify keyboard focus, disclosure, row spacing and saved bytes.

#### Verification on 1 January 2027

On macOS 26.6.2 the two new parameterized tests failed in eight title cases
and six disclosure cases with the original views. They passed after the
change with the rest of the mounted Outline suite in Debug and Release.
The same 21 methods ran in both builds. The two methods cover 22 navigation
and nine disclosure cases. These are mounted development checks.

The ordinary Release app combined the same change with
[the keyboard and scrolling repairs](https://github.com/Joncallim/mostlytext/pull/519)
at `d2bcff30`. One early accessibility probe found no window. The same
process then showed the restored editor. We made no timing judgment from it.

In the [original split-view cases](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8281855174),
all six three-point edge clicks reached the expected source ranges.
The Markdown target at 196563 selected 17 UTF-16 units and appeared in
Preview. Both JSON surfaces selected eight units at 63. Expanding and
collapsing the JSON branch preserved the prior selection. The native rows
kept their 32-point pitch. Both files retained their original bytes.

With VoiceOver active, captions identified both headings. Arrow navigation
changed only the selected row. Return moved to the heading in both panes.
Switching back with the same geometry kept the last heading visible. When
the tab bar disappeared, Preview realigned with the editor's top paragraph,
matching the signed build 10 end-of-file control. Clicking the same row
again returned to the heading. This distinction preserves ordinary scroll
synchronization after the jump settles.

Repeat the repaired paths on the next installed signed build. Build 10
records the failure and cannot qualify the repair.
