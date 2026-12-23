# Reduce the delay between an edit and the visible Markdown preview

In the ordinary Release app on a disposable Mac, a change near the end
of the 1 MiB editor fixture took over a second to appear in both panes.
All six edits eventually rendered the expected result. The virtual
display adds transport latency. The cost of holding up input on the
main thread is independently measurable.

## Scope of this repair

A timing sample during a single edit led from the view into
`MarkdownParseSession.lastText` and the generated Observation setter.
That setter compared the previous and next string using Unicode
normalization, walking an AppKit string through individual character
lookups. The parser uses the private field only to reparse when the
options change. No view needs notification of that assignment. Keep
the observable parsing state, result, source and completion count.

Separately, building Preview blocks asked `MarkdownDocument.isBound`
to verify the exact original bytes. With the editor's bridged storage
the fingerprint takes the slower, noncontiguous route. Keep the byte
check. Once an edit survives the existing debounce, prepare contiguous
UTF-8 away from the main thread and use that value for parsing and
publication. A cancelled or superseded job must recheck ownership
before starting the engine and before publishing. Keep the same owner,
per-document generation, options, cancellation, parser serialization,
stack limits and physical busy counts. No new task per key, cache,
polling or time allowance.

Verify the same source across immediate, debounced and option-triggered
parses. Include two canonically equal spellings with different bytes,
CRLF and a non-BMP character. Check held and cancelled requests and the
ordinary editor. Keep the existing 1.0 limits and the 1.0.1 follow-up
for edit-to-highlight latency. No claim of meeting 50 ms here.

## Bound the work for a current highlight request

The large-file trace also shows two independent point queries in the
colouring path. A point below the final paragraph can cost more than the
visible paragraph work itself. The editor can start from TextKit’s current
viewport instead, within the existing highlighting window. Use that
location only as a hint. Require fresh laid-out paragraph frames covering
the real clip from its upper edge through the lower edge, or the end of
storage. Bound the walk by both fragments and UTF-16 units. Use the
existing point queries on a miss. Keep the existing admission, parse,
styling, notification, revision, selection and visible rectangle checks.
Navigation, session restoration and the gutter retain their existing
coordinate lookup. Do not cache a range across edits or layout passes.

Compare the ordinary highlight request with the point lookup on the
same window, including wrapped paragraphs, line endings and the last
screen. Verify the common path does not query points again, the cap is
respected and a changed or unavailable layout cannot authorize a paint.
Measure the complete edit separately from the synchronous viewport work.

## Let the session request the paint after an edit

A timestamp trace measured the plain redraw followed immediately by the
current syntax colour. Nine of ten edits notified storage twice. One
Unicode replacement spent 5.269 ms in the first notification and 5.002
in the second. The first invalidated layout that the second had to
measure again. The session already requests the plain redraw when its
cache is obsolete and the final redraw when the current parse arrives.
The painter also requested one unconditionally in the storage delegate.

Keep the synchronous edit geometry, shifted range and validator changes
in the painter. Leave the decision to draw a pending or complete result
with the session. Its invalidation still schedules plain text on the
next turn if the parser is slow. A completed result can replace that
request before paint. Keep malformed edit cleanup, scroll, composition,
presentation changes and final storage notification as they are. No
new clock, timeout or wait. Test the request count before leaving the
storage callback. Hold the next parse to exercise both plain and final
paint and check the visible tokens against fresh parsing.

## What changed in the editor

There were two ways for a correct edit to disappear from the screen.
TextKit could replace the paragraphs underneath a stationary clip when
colour arrived. It could also temporarily report a shorter document while
the parse was pending. Applying that height moved the clip before colour
returned. Waiting for correct syntax alone missed both.

The painter now asks the editor whether one current insertion in the
edited area was actually visible. The editor protects only the existing
visible height between redraws. The final check uses the current caret
rectangle, including wrapped rows and the insertion at the end of the
file. It corrects an offscreen caret once and remeasures the paint range.
User scrolling, a new selection, marked text, focus loss, a different
mount or revision and teardown defeat that work. The frame synchronizer
itself does no scrolling. The [design and trace](../../../epic-05-implementation.md)
explain the two clamps and the one deferred layout attempt.

## Evidence from 23 December 2026

All local mounted runs used a disposable arm64 macOS 26.6.2 (25G83)
guest. The ordinary integrated apps used the same pinned Release build
procedure, real editor and Preview, with the guest's own test session.
They were locally built, separate from the signed update rehearsal.
[Measured observations](results.json) identify each local integration
commit, source tree, MacDown2 subtree, executable, 388-file manifest and
transfer. These are local merge identities for comparing the product
inputs. The pull request contains the individual source fixes.

### Comparing the source transfer

The test in `f59cb8a9` failed five assertions against the original
Markdown session. After `e23135b3`, the engine and observers received
the same UTF-8 bytes for the current source even when a later input was
canonically equivalent. All 198 MarkdownEngine tests in 28 suites passed
with the locked Xcode dependencies in the focused harness, both optimized
(4.588 seconds) and without optimization with DEBUG defined (6.612 seconds).
These were local module runs. The unoptimized run used the same compiled
dependencies as the optimized one.

A separate optimized probe alternated between the final heading with
and without its space. The original and edited ASCII files contained
1,048,576 and 1,048,575 UTF-8 bytes, with the same counts in UTF-16.
Each input came from NSTextStorage. The table keeps time spent on the
caller separate from parse and document verification. Times are in ms.

| Operation | Original | Contiguous source after debounce |
|---|---:|---:|
| Submit a bridged change, 12 calls | 53.979–55.541 | 0.000541–0.001291 |
| Native Swift control, 12 calls | 0.000583–0.008917 | 0.000417–0.002833 |
| Parse with heading / without | 170.193 / 281.658 | 113.882 / 114.731 |
| Check exact source, same order | 20.475 / 20.466 | 0.436 / 0.426 |

All four ordinary-app samples for letter, removal, newline and restore
reached the old setter on the main thread. The largest individual stack
counts by operation were 17, 90, 17 and 68. No corresponding sample on
the changed session reached that setter. The reported process peaks
were 402.7 M and 398.1 M. A single pair of app sessions cannot establish
memory stability or a guaranteed speedup.

### Why the extra redraw work is necessary

The first ordinary app with only the source-transfer fix moved the editor
from line 49,921 to 49,807 on the last insertion at 1,309.141 ms. A
separate cold run moved it on the deletion at 1,397.510 ms. The source
and selection survived. [The first failure and repeat](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7978744856)
remain open evidence even though the earlier app and a warm revisit
kept the line visible.

A mounted experiment used the production text system, highlighter and
a separate Swift Testing host. The log records the selected offset, actual
visible interval, clip and frame after each edit. It detected a lost line
in one of three runs. With publication suppressed it detected none in
four. Attribute notification alone reproduced it twice in three runs.
Styling without that notification held position in three runs but the
restored heading remained plain in the display control. Invalidating
layout alone was also insufficient. Neither shortcut shipped.

| Repair | Regression before repair | Result |
|---|---|---|
| Keep the visible insertion across final colour | `424cb4b0` lost the edited paragraph. The first repair missed widened edit ranges, wrapped rows, end of storage and synchronous reader actions. | Measure the real insertion and validate ownership around layout reads. A reader returning to the same offset still wins. |
| Keep the active clip inside the document frame | Three of nine traced runs still lost the final line. The controlled measurement in `644754d3` moved the clip up 1,784 points and lost offset 1,007,004. | Unchanged active clip survives. A live scroll still allows the frame to shrink. |
| Release a request when layout is unavailable | `20aacbf7` retained the old insertion in both missing-layout cases and reapplied a 600-point frame over a newer measurement. | Retry once under the same parse ownership, drop missing geometry and read the latest measurement. |
| Prevent a later theme change from reviving an edit | A first exploratory run overlapped the tail of a different probe. The isolated run also failed the assertion in `a2cf86ab`. | Consume the proposed edit on the first redraw attempt even if no viewport is available. |

With `6c2166e3` the optimized mounted tests passed all eight methods.
In a separate experiment with those same editor and highlighter sources,
all 78 edits kept the selected line visible after settling. Nine windows
used 12-point text with a 1.4 line-height multiple and four used the
app's 13-point configuration at 1.2. All thirteen returned to offset
1,048,323, retained the active editor and restored the original string.
These checks use actual visibility assertions and log readback. A zero
process status from the experimental host alone does not establish the
result.

### Cost of finding the visible paragraphs

On the diagnostic build, the slowest publication took 26.273 ms on a
word edit at the end. Measuring the viewport accounted for 25.732 ms.
The upper point took 6.882 ms and the lower point, below the last line,
18.545 ms. This is different from parsing or applying colours.

On `bcdc3dd6` the new scroll test fell back to point searches on all
four visits. The file uses CRLF, accented text, emoji and wrapping.
The first attempt to limit work did not count paragraphs between a
stale starting hint and the real clip. The control for that failed too.
On `53c3a3f0`, the editor checks up to 128 paragraphs and the 65,536
UTF-16 unit budget before asking for any layout. It verifies the clip
and revision after the read. It still measures the points on a miss.

That first revision failed three assertions across the 1,324 tests.
Smaller files made five clip reads in place of three. Narrowing a
paragraph across the entire clip during publication also made the
visible range look like most of the file in both cancellation controls.
In twelve out of twelve repetitions the range was wrong while the clip
stayed at the top. A forced display still gave nine wrong ranges.

Use the existing point path at or below one million UTF-16 units and
when one wrapped paragraph spans both edges. With the latter change
all twelve cancellation controls saw just the first 301 units. The
tests check the clip origin and offscreen caret in addition to the
visible paragraph range. No navigation or session geometry changed.

### Measured Release results on `75094a82`

The first eleven affected tests passed. With the lock enforced, the
production Release package executable reported 1,324 tests in 194
suites. In the serial run 1,309 methods passed, 15 were opt-in. Eight
of those then passed with the respective flags. The other seven cover
earlier editor path, size transition and reconciliation experiments.
The two read-boundary tests exercise held completions on current code.
The historical trigger in [#19](https://github.com/Joncallim/mostlytext/issues/19)
is still unknown. A separate experiment repeated the 78 edits from
the earlier fix at both font configurations. Every window kept the
edited line visible and restored the expected text and caret.

| Check | Result in ms |
|---|---|
| Parse and collect all captures, 1,000,008 bytes | 325.341 total against 500 |
| Insert with 100 carets, 1,000,000 bytes | 12.696 against 50 |
| 12 word edits, 1,048,804 bytes, mounted session | 6.504 maximum call, 8.845 maximum settlement |
| Same fixture through the production highlighter | 1.660 maximum call, 8.274 maximum settlement |
| Initial setup including the full parse on that fixture | 704.894 for the session, 716.658 via the highlighter |
| Move to tail, return, undo and redo through bitmap readback | 65.211, 20.817, 10.541, 15.366 |
| Retire the old cache on a structural edit, 1,060,080 bytes | 8.654 input return |

The 500 ms target covers the original full-highlight fixture and
method. Opening and preparing the editor on the other fixture took
longer. Settlement, all of AppKit input and synchronous highlighting
are three distinct measurements.

The ten input cases used the existing production store test, from
before `insertText` through storage, queue, detached parse, main-actor
publication, rendering, display and bitmap readback. The post-edit
sources ranged from 1,060,401 to 1,060,418 UTF-8 bytes and 1,060,398
to 1,060,415 UTF-16 units. All ten edits were actually visible. All
matched the independent accent range and pixel checks. Eight missed
50 ms. The first word and middle word passed in 19.543 and 28.964 ms.
Deleting at the start took 138.495 ms, including a 127.511 ms wait for
main-actor publication. These intervals overlap other work.

On a separate optimized build with nested, in-memory timestamps, the
longest viewport query within the painter fell to 3.185 ms. A complete
synchronous publication still took 8.832 ms after a Unicode replacement
and 8.155 ms after CRLF replacement. The trace includes a plain redraw
and the redraw in the current colours. Each one notified storage.
The two notifications for the Unicode case occupied 5.269 and 5.002 ms.
Point measurements made by the independent test observer after
publication remain part of the end-to-end clock. They are outside the
painter. A separate time sample showed AppKit updating text element
ranges during insertion and invalidating layout during attribute-only
notification. Sample counts alone cannot assign precise elapsed time.


### Single request for a new paint

When the parser was held on `b7d4c494`, the storage callback asked
for a competing redraw. The new test failed at line 105 of
`MarkdownViewportSessionTests+ImmediatePaint.swift`. After removing
that request, the test checks both sides of the wait. The obsolete
heading colour disappears during the hold and current syntax returns
after release. The session still requests the pending and final
paints. A fast result can now supersede a pending one.

On `84a654c2`, 23 focused checks passed. In the locked Release build,
34 focused checks passed and the serial run of EditorCoreTests,
HighlightingTests and MarkdownEngineTests reported 1,325 methods in 194
suites. Of these, 1,310 passed and the same 15 required explicit flags.
The eight selected methods passed separately, including composition,
undo, movement, held completions, fresh parse comparisons and cache
retirement. The seven historical experiments stayed disabled.

| Measurement on the final package | Milliseconds |
|---|---|
| Original full-highlight fixture, parse and gather | 266.652 |
| Mounted insertion with 100 carets | 8.102 |
| 12 edits in the mounted session, slowest call and settlement | 9.499 and 12.379 |
| Same workload through the highlighter | 1.284 and 5.877 |
| Initial setup on that fixture, session and highlighter | 727.222 and 694.553 |
| Structural edit, input return | 8.687 |
| Move to tail, move back, undo, redo through bitmap readback | 65.547, 14.409, 11.061, 13.378 |
| Word at start, middle and end through bitmap readback | 18.664, 28.606, 64.576 |
| Delete at start and word boundary edit | 132.844, 52.889 |
| Unicode, CRLF and structural newline | 87.053, 95.398, 98.002 |
| Shorter and longer replacements | 57.732, 54.161 |

All ten edits changed the pixels and matched the oracle. Eight still
missed 50 ms. The delete took 56.278 ms through storage return and
122.554 ms from parse request through resolution, including overlapping
work. The result reached publication 0.048 ms later. This run has a
different breakdown from the earlier delete. A single stage does not
explain both misses.

A separate trace of the same production sources and fixture measured
one notification for each of ten edits. The maximum inclusive local
publication was 7.597 ms. The paint within it took 7.467 ms, including
6.551 ms notifying storage. Measuring the viewport within the session
peaked at 0.145 ms. These are nested measurements. The separate test
observer still called the point path, up to 19.787 ms, while confirming
the visible range. Its cost stays in the measured end-to-end results.
These samples do not establish a general 8 ms bound. We did not change
the complexity of a full Markdown parse or the regression limits.

### Visible editor and Preview together

In an independent experiment with the final editor and highlighter
sources, each of 13 windows kept all six edits in view. Both the nine
12-point and four 13-point cases retained focus and restored the original
string with a zero-length selection at 1,048,323. The package and
ordinary app are separate runs.

The ordinary Release app for `11f720b2` combines the product changes from
`84a654c2` with the other pending repairs, including the editor and file
work. Its MacDown2 subtree was
`e27c3521ad7642a8aa5eac07506e9ac812695861`. Recombining the revised
folder search test head `fed575e6` produced the same tree. The final
test comment and this record do not change measured behaviour.

The 1,048,576-byte file is ASCII with 12,480 numbered sections, a
final heading and a 245-character last paragraph. The guest opened it
in split view. At lines 1, 24,961 and 49,921, remove the space after
the hashes, then type it again. The client started recording before
each keystroke. Each observation lists receipt time since key dispatch,
the number of consecutive frames with these pixels and the count of
purple pixels in the region. The heading regions exclude the caret.
The screen capture includes transport, scheduling and display latency.
It cannot isolate keyboard handling or the paint time on a physical Mac.

| Launch | First changed editor pixels | Heading colour restored | Last changed Preview pixels |
|---|---|---|---|
| First, six edits | 196.623–263.262 ms | 1,281.427–1,330.084 ms | 727.216–905.638 ms |
| After quitting, six edits | 145.790–225.216 ms | 1,186.287–1,508.994 ms | 634.860–929.104 ms |

For every pair, the pixels before retyping matched the deleted state
in both panes. The final pixels matched the initial state in both panes.
Heading colour disappeared and returned. The final section remained
visible near the top. On an earlier build the capture region was too
low for that heading and missed both editor transitions. These entries
in `post11` have null times. The wider recording in `repeat11`, the next
launch and both final runs sampled the actual heading. No earlier result
was replaced. The wait to restore heading colour is substantial. Keep
it in the release responsiveness review even though the 50 ms target
moved to 1.0.1.

After the second launch, inserting a Z at offset 1,048,323 yielded
the expected 1,048,577-byte recovery copy with the unmodified disk file.
Save then produced the exact edited bytes. Undo recovered the original
while disk still held the edited file. Redo rendered the edit again.
The stored session selection briefly still reflected Undo while the
window showed the insertion. After another Undo and Redo with a later
read the session reached (1,048,324, 0). A final Undo and Save restored
the original hash. This does not establish immediate crash persistence.
A separate check on the previous app also recorded the lag.

### Repeating the package measurements

Use the committed package lock and `swift test -c release --force-resolved-versions
--no-parallel` in MacDownKit. Select
`EditorCoreTests|HighlightingTests|MarkdownEngineTests` with `--filter`.
The guest ran the built test bundle with Swift Testing serially. For
the additional methods use one filter and set the listed variable to 1.

| Suite | Variable |
|---|---|
| `MarkdownViewportBudgetBenchmarkTests` | `MACDOWN_VIEWPORT_BUDGET_BENCH` |
| `ViewportHighlighterBudgetBenchmarkTests` | `MACDOWN_VIEWPORT_BUDGET_BENCH` |
| `ViewportDisplayBudgetBenchmarkTests` | `MACDOWN_VIEWPORT_DISPLAY_BENCH` |
| `ViewportMountedLifecycleOracleTests` | `MACDOWN_VIEWPORT_LIFECYCLE_ORACLE` |
| `ViewportMountedLifecycleDisplayTests` | `MACDOWN_VIEWPORT_LIFECYCLE_DISPLAY` |
| `ViewportCacheRetirementBudgetTests` | `MACDOWN_VIEWPORT_CACHE_RETIREMENT_BENCH` |
| `MountedHighlightingReadBoundaryTests` | `MOSTLYTEXT_HIGHLIGHT_READ_DIAGNOSTIC` |

Two independent reviews of the integration followed the editor, Preview,
file, session and distribution changes. They identified a separate
Preview Only relaunch case for [#12](https://github.com/Joncallim/mostlytext/issues/12).
The checks above concern split mode. They do not certify a signed
candidate, the historical parser trigger or an overall response budget.
