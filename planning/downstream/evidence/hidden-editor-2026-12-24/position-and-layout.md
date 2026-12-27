# A large unwrapped document after relaunch

## Why the first edit matters

A previously hidden tab can have the correct saved character and
still open with the insertion point off screen. Separately, asking
AppKit where to draw the text can force it to visit a whole file.
Changing the time limit would leave both problems in place.

## What failed first

The [pull request](https://github.com/Joncallim/mostlytext/pull/494)
and [main](https://github.com/Joncallim/mostlytext/actions/runs/52044192790/job/160919790626)
at `648e2e603a6424ac8dd617f432b2afc3a9dd3af5` had the same source tree.
The four original positions passed on the pull request. On main the
first one did not reach the pre-edit caret check. The [first report](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8111139530)
records the exact failure. The wait required a scrolling Preview and
completed restoration. The log did not distinguish them. The old and
new tests have a 12-second limit and require 400 ms of stability.

In a protected macOS 26.6.2 (25G83) guest the unmodified mounted
case passed in 34.116 seconds. [A separate diagnostic run](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8111786695)
lost the insertion at offset 60 in the background tab. Its rectangle
was empty before the edit. Typing brought the insertion into view.
The selection, document and disk checks passed. The later trace
identifies a sufficient cause for each kind of failure it reproduces.
It cannot recover the missing state of the hosted Mac.

## Reproduce the document

Generate `LargeMarkdownPreviewAppTests.source()`. Replace the first
three ASCII bytes with `## a` for offset 4. For the later offsets add
60 copies of `x` to that replacement. Each byte is one UTF-16 unit.
Insert `b` at the tested offset. Leave the Outline expanded, the
editor unwrapped and the split at half width.

| Offsets | Original bytes | SHA-256 before editing |
|---|---:|---|
| 4 | 1,048,577 | `fdfa8b0df75215fdaaff988cbd9720aebfc98becf03a377935f8d86f5066bffe` |
| 34, 54, 60 | 1,048,637 | `4880194484220721a8809886b2aa16c5b1ba0f8872e0b03224606bf720b31041` |

## Separate layout cost from visibility

Two independent probes identified unwrapped origin reads. In the
first main-thread sample, 306 of 365 observations inside presentation
included both the text container origin getter and a layout request.
A second sample found 388 of 482 there, plus 115 of 311 in the
readiness helper. Sampling changes elapsed time. These are stack
observations only.

A separate native control recorded the requested TextKit 2 ranges.
For 20,180 repetitions of `## test heading\n\nParagraph section of ordinary text\n\n`
the same view at widths 200 and 122 points asked for all 1,069,540
units at each cold origin read. With wrapping enabled it asked for
none. [AppKit's origin](https://developer.apple.com/documentation/appkit/nstextview/textcontainerorigin)
depends on container usage as well as the view bounds and insets.
A short, wide line also triggers the full request. Use that smaller
case to enforce the limit without a stopwatch.

For the separate visibility check, present the background controller
with an initial frame 780 points wide before activating it. Repeat
at requested heights 501, 553, 607, 738, 445, 300, 700, 552 and 554.
Two requests were clamped to 680. Restore offset 60 at y = 0 with
permanent scrollbars. Set the final window to 780 by 553. Compare
the first insertion in screen coordinates with the real clip and
the right edge of the ruler. Then type once and repeat the checks.

All nine original trials failed the same four pre-edit assertions.
The clip origin stayed at (−59, 0). Widening the view changed the
clip from 299 by 392 to 316 by 409. The right and bottom insets grew
by exactly 17 points each. The text view also replaced its estimated
height. [The earlier rounding repair](unwrapped.md#what-happened-during-the-resize)
required unchanged height and clip dimensions and so abandoned the
saved column. The user had not scrolled. An origin-only experiment
cut this nine-case Debug run from 75.389 to 26.733 seconds but missed
all nine insertions. Calling `tile()` before measuring also missed
all nine. Neither experiment is a passing performance result.

## Before and after the first repair

The local build uses the pinned dependencies and a foreground test
entry point restricted to a disposable guest. The test host includes
the selected Swift Testing sources and removes the application entry
point. This exercises production editor, window, file and Preview
code. It does not establish installation or signing. The first build
of the cold-read fixture stopped at an ambiguous floating-point type.
Spelling the native scalar type explicitly allowed the test to run.

At `2ad4e680` the 270-unit regression recorded one full range request
at each width. The measured origins were (3, 8) and (8, 24). The
controlled hidden-tab case failed four checks before the edit. All
four original positions passed in that same invocation. At `8bd66193`
the seven focused tests passed, including those failures. An unwrapped
line can now begin five points further right than it did in the
narrow view. This is intentional. Its left margin stays aligned with
the short line and the configured inset.

An independent source review identified two more cases. At `f8e97a8f`
a row under the bottom inset moved the view sideways. Changing the
outer bounds from the constraint callback moved the view from x = 0
to 657.697265625. This was a controlled resize during restoration.
At `f00754e7` both checks passed. A separate test-only sweep at the
same source passed all nine first and second insertion checks in
25.294 seconds. The first integrated run at that revision still failed
one assertion in a separate short-file test, described below.

## A short file with extra space

The first `onlyTheRestoredSessionCanRevealAnOldColumn` session with
permanent scrollbars failed at the lower edge of the clip. We did not
capture its first coordinates. Sixteen paired runs did not reproduce it.
In a controlled comparison, applying the package default after the
400 × 300 pane was sized changed the inset from 8 to 308. Both styles
then failed at the same predicate. The second line began at y = 327.2,
below the visible area. With the document app’s explicit setting the
line began at 27.2 and both controls passed. The app fixture now
reapplies its setting at the final size. The padded editor has a
separate end-of-file check with a matching nonzero scroll position.

At `27b37950` the 12 restored-column cases passed. The padded check
failed for both scrollbar styles. The fixture ends with a mixed-script
line after CRLF and the insertion is at UTF-16 location 155.
The permanent bars retained y = 300, but the raw lookup could not
find a fragment there. With overlay scrollbars the text view shrank
from 692.8 back to the 300-point clip inside the setter. The maximum
offset was zero, so the editor discarded the requested 300 points.
Calling `tile()` first made no difference. A middle line in a longer
document with normal margins stayed visible at y = 300 in both styles.

This comparison showed why restoring the margins alone was insufficient.
At `62f1d4f7` the clip retained y = 300 in both styles. Testing 300,
309, 316, 318, 320 and 326 showed a second limit with overlay bars.
The last three stopped at 316, the two 308-point insets less the
300-point pane. In the revision below only a nested shrink below
the existing margins can retain the measured height. It must belong
to the active saved insertion, width and edit. The frame cannot grow
through that check. The shared paragraph walk still stops after
512 fragments or 65,536 units of end-of-document fallback. Only the
saved column supplies positions relative to the unwrapped text origin.

The independent review covered fixed and wrapped coordinates, selection
ownership, real scroll interruption, view size changes and the reading
offset. It led to the covered-row, interrupted-size and partial-scroll
cases above. It was a source review. The recorded runs provide the
separate execution evidence.

## Results on the corrected source

Commit `749c8fb6d3b02accea944bca6412f29157b46eaf`, MacDown2 tree
`51b2f1d49e19be992e799d983d3570143c1d5a40`, built for arm64 with
Xcode 26.6 (17F113), Swift 6.3.3. The guest ran macOS 26.6.2 (25G83)
with four virtual CPUs, 8 GiB of memory and a 1024 × 768 screen.
The Debug and Release foreground test hosts agree on 1,914 tracked
input files, the single entry point change and 137 added test sources.
The build uses the project generator and checked-in pins, the
`MacDown2` scheme, `-onlyUsePackageVersionsFromResolvedFile` and
`-skipPackageUpdates`. For the foreground tests only, the test target's
support is linked into this process, with `ENABLE_TESTABILITY=YES`,
`ENABLE_TESTING_SEARCH_PATHS=YES` and `RELEASE_PREVIEW_PROBE`.
The foreground program runs Swift Testing with `--no-parallel --filter`.
This also allows observation of production AppKit layout inside the guest
without opening actual user work on the build machine.

| Scrollbar preference | Configuration | Tests / suites | Four original positions | Inactive narrow tab | Total |
|---|---|---:|---:|---:|---:|
| Always | Debug | 8 / 4 | 12.583 s | 2.779 s | 17.375 s |
| When scrolling | Debug | 55 / 7 | 11.128 s | 2.788 s | 154.696 s |
| Always | Release | 8 / 4 | 9.990 s | 2.466 s | 14.537 s |
| Always | Release | 55 / 7 | 10.037 s | 2.485 s | 140.175 s |
| When scrolling | Release | 8 / 4 | 9.967 s | 2.388 s | 14.407 s |

All five selections passed. Times are totals for whole test methods
and overlap across selections. The four-position time includes four
independent setups and edits. Each wait retains its individual deadline.
The narrow inactive-tab reproducer specifically forces permanent bars.
The other cases use the preference or explicitly cover both styles.
All 50 screen observations before and after edits were inside the
usable rectangle after accounting for the ruler and scrollers.

A separate Debug run extended only the two test argument lists as
described above and printed the actual coordinates. The nine height cases
passed in 27.743 seconds. Both styles preserved each of 0, 300, 309,
316, 318, 320 and 326 within a point in 1.347 seconds. All 18 caret
observations for the height cases and all 14 end-of-file observations
were inside the usable area.

The broader run includes opening Preview with the unmodified
1,048,576-byte file, navigating away and back, switching views, tab
restoration, and applying a replacement. Release recognized a populated,
scrollable Preview after 1.146 s and the replacement after 1.067 s.
These are Preview observations. They do not measure keystroke-to-paint
latency or establish a cause for the first hosted timeout.

The focused selection was
`UnwrappedOriginTests|restoredUnwrappedSplitShowsTheFirstEditedHeading|unwrappedColumnSurvivesTilingBothScrollbars|onlyTheRestoredSessionCanRevealAnOldColumn|scrollDuringColumnRestore|initialRulerAlignmentLeavesReadingAndLaterSidewaysScrollingAlone|restoreAboveBottomInset`.
The broader selection was
`SessionViewStateRoundTripTests|WindowControllerEagerEditorTests|LargeMarkdownPreviewAppTests|EditorCompositionDisplayTests|lastColumnAfterWideUnicodeTextIsReachable|onlyTheRestoredSessionCanRevealAnOldColumn|restoreAboveBottomInset|scrollDuringColumnRestore|readingTheOriginDoesNotLayOutEveryParagraph`.
These filters match both suite and source names in Swift Testing.

## In-flight work while switching, editing and closing

With the same test hosts, use
`--no-parallel --filter 'MountedFileAndHighlightTests|OutstandingGrammarWindowTests'`.
This uses the earlier [held-language fixture](https://github.com/Joncallim/mostlytext/issues/19#issuecomment-7990675522)
with SHA-256 `e5de7048929c769eb9744eb37678bc029765368115ad81d73e9e3e6291997768`
and the current sources for the grammar, file, editor and app owners.
The guest ran three tests in two suites in 28.904 s (Debug) and 21.865 s
(Release). In each run the 23 visible ranges matched a fresh parse
with zero stale styles. An edit after a failed close and retry matched
32 of 32 styling runs. All 13 outstanding tasks finished. Twelve were
cancelled and the identity-preserving file move continued without
cancellation. In the separate lifetime case the old editor, viewport and
highlighter were gone before releasing and joining the held request.

Both logs contain the pinned validator's “version unchanged after
stale results” message. This is the `.stale` branch in
`SinglePhaseRangeValidator.completePrimaryValidation`, which does
not reschedule validation at the same version. The checks above compare
painted styles after the work is released. These current checks do not
recover the offset or the failing order of the historical read in #19.

## Editor and file regressions

The guest also ran a test package prepared with
[`run-current-line-theme-probe.py`](../../../../.github/scripts/run-current-line-theme-probe.py).
The checked-out package and the prepared test package agree on all 25
locked revisions and 199 copied test sources. A before-and-after check
covered 1,916 repository inputs. Build the test bundle with
`swift build --force-resolved-versions -Xswiftc -enable-testing --build-tests --jobs 5`
and the indicated configuration. The owned Swift Testing helper launched
its executable with `--testing-library swift-testing --no-parallel` and
the following filters.

| Filter | Debug | Release |
|---|---:|---:|
| EditorCoreTests and ViewportCaretReflowTests | 1,035 tests in 109.895 s | 1,030 in 63.528 s, then 5 in 0.551 s |
| Replacement, version checks, viewport and byte geometry | 41 in 56.620 s, one Release-only skip | 41 in 57.729 s |
| HighlightPerformanceTests | Outside this local filter | 4 in 1.022 s |

The first Release pass excluded `EditorHundredCaretPerformanceTests`
and ran it on its own immediately afterward. The 100-caret insertion
took 10.048 ms. The gutter and status update check passed its own 8 ms
criterion. The full highlight took 243.443 ms for 1,000,008 bytes
including parse (189.361 ms) and query (54.076 ms). Keep the three
budgets separate from the user-visible edit response below.

The exact second filter was
`NeonReplacementEditTests|HighlightingSizeFallbackLifecycleTests|ViewportHighlighterIntegrationTests|OnePhaseStyleVersionTests|LocationTransformerByteGeometryTests|LocationTransformerTests|MarkdownViewportPainterTests|MarkdownViewportParseQueueTests`.
Only `widenedBackgroundTypingMatchesAFreshHighlighter` was disabled
in Debug. It passed in Release.

Back in the app test host, the same 49 external file tests across
nine suites passed in 16.607 s in Debug and 13.441 s in Release.
The filter was `ExternalSourceFidelityTests|ExternalFileControllerMoveRetryTests|ExternalFileControllerCloseRecoveryTests|ExternalFileControllerLiveLatencyTests|ExternalFileControllerBaselineOrderingTests|ExternalFileControllerBindRetryFlowTests|ExternalFileControllerRecoveryTests|ExternalFileControllerSaveAsNoticeTests`.
This includes the mounted selection clamp, dirty and clean moves, marked
input during reload and conflict resolution, and the close paths. Single
real controller measurements below keep the wait for file events separate
from reconciling the document. Times are in milliseconds.

| Release bytes | First signal after rename | Measured debounce | End of wait to model and editor | Rename to model and editor |
|---|---:|---:|---:|---:|
| 1,000,000 | 0.123 | 160.089 | 9.208 | 169.470 |
| 10,000,000 | 0.183 | 154.334 | 85.166 | 239.709 |

These observations end at the model and editor. The installed app,
whole-process measurements and exact-candidate manual checks have their
own scope in #12.

## Input through the displayed frame

Run `ViewportDisplayBudgetBenchmarkTests` with
`MACDOWN_VIEWPORT_DISPLAY_BENCH=1` in a separate optimized process.
The test uses production editing, a visible window, a fresh parse,
rendered style comparisons and a bounded bitmap readback. Each image
changed and showed the expected color. All ten edits used local parsing
after the initial full parse. Seven missed the 50 ms target for 1.0.1.

Columns give lengths after each edit and elapsed milliseconds between
successive observations. Request means the storage event to the parse
request. Publish includes queueing and work up to publication. Style
ends at the first matching observed style. Display includes returning
from display and reading the pixels. Total starts at the input, before
storage, and ends at bitmap readback.

| Edit | Bytes | UTF-16 | Storage | Request | Publish | Style | Display | Total |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| begin-word | 1,060,415 | 1,060,412 | 0.597 | 0.029 | 11.388 | 5.582 | 0.559 | 18.154 |
| middle-word | 1,060,416 | 1,060,413 | 2.641 | 0.019 | 16.401 | 4.665 | 4.343 | 28.069 |
| end-word | 1,060,417 | 1,060,414 | 4.665 | 0.015 | 18.880 | 28.699 | 7.946 | 60.205 |
| begin-delete | 1,060,416 | 1,060,413 | 0.275 | 0.014 | 121.903 | 6.568 | 2.377 | 131.138 |
| word-boundary | 1,060,417 | 1,060,414 | 2.714 | 0.014 | 35.476 | 6.759 | 4.826 | 49.789 |
| unicode-replacement | 1,060,418 | 1,060,415 | 0.284 | 0.025 | 65.128 | 15.297 | 5.262 | 85.996 |
| crlf-replacement | 1,060,417 | 1,060,414 | 0.252 | 0.012 | 66.934 | 15.467 | 5.096 | 87.762 |
| structural-newline | 1,060,418 | 1,060,415 | 0.269 | 0.012 | 66.486 | 15.420 | 5.343 | 87.530 |
| replacement-shrink | 1,060,401 | 1,060,398 | 4.752 | 0.017 | 20.250 | 24.827 | 7.248 | 57.095 |
| replacement-grow | 1,060,418 | 1,060,415 | 0.245 | 0.013 | 20.133 | 26.101 | 6.573 | 53.066 |

The longest interval on deletion ran from the parse request through
publication. That observation alone does not attribute it to parser
runtime. No additional debounce was configured. These are single
guest observations. Keep the [earlier misses](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8091909918)
and repeat the user-facing checks on the verification candidate.

Run `ViewportMountedLifecycleDisplayTests|ViewportMountedLifecycleOracleTests`
with `MACDOWN_VIEWPORT_LIFECYCLE_DISPLAY=1` and
`MACDOWN_VIEWPORT_LIFECYCLE_ORACLE=1`. Movement to the tail, movement
to the top, Undo and Redo reached matched pixels after 89.254, 20.128,
12.755 and 13.546 ms respectively. The original contains 1,049,851
bytes and 1,049,848 UTF-16 units. Direct composition calls in the
oracle check preserve the marked input contract. They do not establish
the system input method experience.

With `MACDOWN_VIEWPORT_BUDGET_BENCH=1` the separate
`MarkdownViewportBudgetBenchmarkTests` case used 1,048,804 bytes.
Its twelve direct calls took at most 6.103 ms and settled within
8.360 ms. Neither number measures visible paint or all synchronous
slices. These timings do not change any acceptance limit.

## Launch limit on the local build

The separately built ordinary Release app retained hardened runtime,
the original entry point and all 1,914 checked inputs. It contains no
test files. The first local packaging check used the public name
`mostlytext` inside the app. The project [embeds](../../../../MacDown2/project.yml#L256-L259)
the same program as `mostlytext-cli`. Comparing the two executables
returned identical bytes. No rebuild was required for this check.

On 27 December 2026 at 05:53 UTC, after verifying all 611 transferred
file hashes and the bundle seal, the ad hoc app stopped in the loader
before it opened the French editor fixture. The loader refused Sparkle
with a Team ID mismatch. Both the executable and embedded framework
reported no team. The crash report SHA-256 is
`e2101f8953d472fd19624c44a208c2e91e0a3dc6a65fce8e030f0dd9c78907ca`.
The fixture was unchanged. No application case passed on that launch.

Keep [library validation](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.disable-library-validation)
enabled. The [distribution signing procedure](../../../../release/macos/sign-notarize-dmg.sh#L310-L366)
uses an explicit team identity and seals the nested helpers, framework
and app. Neither a development signature nor a passing test host
proves launch of a private Developer ID installer.
