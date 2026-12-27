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
