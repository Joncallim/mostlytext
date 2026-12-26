# Show the selected insertion point before the first edit

A jump can select the right character but leave the reader looking at
a different paragraph. A person following a math error with Reduce Motion
enabled uses this immediate jump, including when returning from Preview
Only. Check the first visible paragraphs and the physical insertion point
before typing. Correct the position only while that command still owns the
selection. A delayed correction could move someone who already scrolled
or began typing. Keep the existing animated, multi-selection and plain
scroll commands separate.

## What the first failure establishes

[Debug on the combined source](https://github.com/Joncallim/mostlytext/actions/runs/51943333238/job/160598661147)
reported one issue across 1,354 tests in 184 suites. In the paragraph
case with explicit reselection, UTF-16 offset 305 was outside the first
reported range `{426, 304}`. The failure was in the setup of
`ViewportCaretReflowTests.repeatedNotifications`. No edit or repeated
selection had run. The five earlier oracle tests passed separately.

The pull request head was `5724bb46fc4679c265a9bc2f9b3a79c72a3e0621`.
Its tree `65f77f06da67b2466fb3044ac0939d63a5ab25d0` matched the test
merge `d0236e4ead70ac8ba914d8ec4e79b498fe23cde7`.
The [original log archive](https://github.com/Joncallim/mostlytext/actions/runs/51943333238/artifacts/17912611488)
had SHA-256 `26eaf0b0598683c39856d15d7e7ac5ec4c7f7f27b354a55fe9038a208693278d`.
The candidate log had SHA-256
`17626bb507add4604cf3d7c5fed8bc181275b82ecb8d96a3659b503f6c8d7452`.

This repeats [the earlier range](reveal.md) despite the extra initial
layout in the fixture. The earlier resize repair addressed a caret below
the window. Neither hosted run captured the actual caret rectangle, the
clip origin or the width in use during the jump.

## Distinguishing the cases

Use the same 1,007,312 UTF-8 bytes and UTF-16 units, heading and
550-by-290 window. Preserve the original observation. Vary the initial
vertical position, width change, scrollbar style and preselection on
fresh mounts. Compare the bounds before and after the first range lookup
and the physical insertion segment, even on a miss. Only use the extra
internal measurements to understand the path. Geometry reads can prompt
layout themselves.

## Reproduction and decision

On an isolated macOS 26.6.2 guest, the unchanged Debug selection
`ViewportCaretReflowTests|EditorSourceRevealTests` passed 23 tests in
57.601 seconds. The first read included the insertion in 24 geometry
cases, 56 pre-jump wrap changes, 48 resize scenarios, 48 variants with
a focus transfer and 48 jumps back to the heading. Twenty scenarios in
each resize set actually retiled inside the jump. The others held the
prior geometry. Neither the passing cases nor the following reproduction
explain the hosted range miss. Keep tracking it on
[#5](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8094150753).

The [same first report](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8094150753)
records a distinct fault. With the first line of the insertion half a
point above the viewport, the visible paragraph still includes the
target. The actual caret is clipped. This occurred once in each of eight
groups with overlay and permanent scrollbars, across 1,284 positions.
The small regression uses one jump at offset 40 in a mounted plain-text
editor. In the failing case, the caret began at y = 200 and the clip at
200.5 (rounded for display). Both native requests left the clip there.
Exact alignment passed. This also fails without Markdown, parsing,
Preview or a change to the document.

### Implementation boundary

Keep the first native scroll and the existing limit of one synchronous
correction. Use the measured segment to position the existing clip view
directly when AppKit missed it. Reuse the animated jump's calculation
for a distant miss. If only the edge is cut off, reveal just the missing
part. A visible line must stay put. Preserve the horizontal position
when already in view, including a negative origin beside the ruler.
Constrain the new position before applying it. Drop the correction if
a resize, scroll, selection change, new revision, composition, replacement
clip or detachment invalidates the measurement. Use the existing request
object even for a new command at the same character. Finish once, with
the existing coalesced notification to Preview.

Keep both original range and physical assertions. If the first range
misses again, capture its clip and physical segment on that same failure
without a second try. Test supersession during the constraint as well as
before measurement. Recheck both wrap directions, existing cancellation
tests and the optimized build. No polling, delayed scroll, extra edit,
change to the parser or timing exception is part of this repair.

## Results on 26 December

The direct correction passed the half-point failure, exact alignment,
newer-scroll test and 41 broader tests. All 1,284 edge positions and
the 120 geometry, resize and focus variants passed on that first repair.

Independent review identified another way to use a stale measurement.
A view read can finish a resize while the selected character and document
revision stay the same. Two controlled rewraps then failed on the first
repair. One changed width during the clip read. The other changed it
during the mount check after constraining the proposal. In both cases the
line had moved but the old correction still changed y from 85.3 to 84.8.

The final version captures wrap width before measurement and checks it
after the mount and bounds reads. It leaves the latest position alone
in both tests. The focused reviewer checked that change and both failures
against the new tests. Five separate first-column jumps from horizontal
positions 0, 13, 52, 200 and 412 cleared the ruler on the earlier repair.
The normal mounted path already handled these jumps.

The selection below passed **42 tests in four suites** with zero skips
in Debug (75.564 seconds) and Release (36.507 seconds). It includes the
new clipping, cancellation and rewrap controls, prior scrollbar transitions,
larger documents and the earlier reported failing case. These results
apply to the change on top of `5724bb46`. Keep the first hosted failure
open. The guest and the hosted runners differ. This check neither proves
the cause of that failure nor qualifies a signed candidate.

Build the existing current-line probe package with its locked pins and
testing enabled on Xcode 26.6. Run the Swift Testing helper serially on
a disposable logged-in Mac with this filter.

```text
ViewportCaretReflowTests|EditorSourceRevealTests|EditorAnimatedJumpTests|EditorLargeScrollGeometryTests
```

SHA-256 values below are for the tested production file and raw guest
output, excluding the transfer and environment headers.

```text
0609f649bc4dffa0edda9088f24eb521dc5c8eef14839f85b6acd1b06b5cea90  EditorTextSystem+CaretJump.swift
ff626eb32c351ac950fdba46f0c903623c94bbe9fd46b899a8dd5f6b91e5d5a0  first small failure
8e33298beeedf291b0fa8c76adb8ce11b8d90fad00563bea44e5ee1b95dcc86b  two stale corrections
6ab6e12dd16b193a8ec8d4ab64adb5733eb0ff9f572dfeca2232ab55a5a6911c  Debug
ecc450c892dd047cabc338c3ae4ea0fe5c9a208886ae8b438f39704f32b9c1f0  Release
```
