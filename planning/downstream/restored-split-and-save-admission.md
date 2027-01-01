# Saving a draft and reopening a long split window

## Owner summary

A delayed notice about an unchanged file should leave Save As available.
On reopening a document, Preview should follow the paragraph the editor
actually shows. These changes cover two places where the window can act
on an earlier observation. Preserve real change detection, the reader's
latest navigation, and the original files. Leave the file format, the
parser, the Preview renderer and its page sizes alone.

## Evidence and scope

[The first full app run](https://github.com/Joncallim/mostlytext/actions/runs/52130426147/job/161195768188)
on [24a93165](https://github.com/Joncallim/mostlytext/commit/24a93165b61ac46bfb74afdd5f829d7eacfd73ac)
reported two failures across 1,112 methods. This branch builds on
[98ef2de5](https://github.com/Joncallim/mostlytext/commit/98ef2de505044abea64ef599b501faefd9524b0b).
The Save As test missed its controlled publication point before typing.
The paged split test saw section 178 at a Preview origin of 8,856 points
with section 165 in the editor. Another run at the very same Preview
origin had section 177 in the editor. Neither log records the sequence
of callbacks that led there. Keep those results on [#6](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8125640743).
Distinguish each demonstrated defect from an inference about that run.

## Changes to verify before landing

* An observation of the original disk content can reach a dirty window
  after it captures a Save As request. A second report of that
  exact revision must leave the live draft and its generation alone.
  Handle this in the window's existing external-file reconciliation.
  Check the existing Workspace reservation for the active document and
  its recovery epoch before ignoring a duplicate. Without that reservation
  even a duplicate must still advance the dirty document's generation.
  Quit and launch recovery depend on observing that change. The first
  trial broke the Quit check by ignoring the duplicate unconditionally.
  Keep the existing publication checks and the original recovery tests.
  A shared digest alone is insufficient. New timestamps, file replacement,
  missing files, conflicts, local edits, document switches and changes of
  lifetime must still go through their existing checks. Test publication
  and refusal with real files. The Undo test should wait for its own
  original file observation before deleting and distinguish failure to
  start writing from completion without publication.
* A restored pixel offset can move the clip while TextKit still describes
  the previous viewport. Test the source offset delivered to the first
  listener against the laid-out viewport in the same real text system.
  Resolve only the mounted viewport as part of the existing reading
  request. Check ownership again after layout, which can synchronously
  deliver a new request, detach or user scroll. Keep the selection,
  source, scroll bounds, horizontal column and existing cancellation
  rules. Do not add a timer, another document scan or a new scroll owner.
  Retain the rendered-text check on the long split document.
* An accepted Preview line carries a source location, even when the
  editor has never been shown. The first optimized run of the combined
  checks found both panes on section 84 after a move to section 80.
  A separate trace captured offset 1,520 before attaching the editor,
  1,596 while restoring, then 1,520 when settled. This shows a way to
  measure too early. The failing run did not record the pending state.
  Check the hidden anchor and start the stability interval for a split
  window only after the editor has finished restoring it. Keep the
  existing time limit, rendered heading, distance and exact section
  assertions. In Preview Only, a pending editor anchor must survive
  until an editor is attached.
* Exercise a real clip with two passes before the next display. Verify
  the offset in the first scroll callback against the laid-out paragraphs
  at that instant, and against the selected section after display. Keep
  the two existing passes. Use only the current viewport and validate
  the request, attachment and revision after any layout. A source
  position must never win over newer navigation or a different mount.
* The mounted exponent check must capture complete text and attachment
  layout together with its image. Require both the accessibility labels
  and the expected attachment counts in the existing bounded fixture.
  Keep incomplete earlier reports as separate results.

Use controlled before and after cases, the existing mounted regressions
in Debug and optimized Release, and the complete hosted checks. Cross-check
the final installed candidate separately. No change to the launch gates
or the deferred edit-to-highlight measurement follows from these tests.

## Selection changes when replacing the document

[The second full app run](https://github.com/Joncallim/mostlytext/actions/runs/52157533492/job/161282580948)
at [43d6a932](https://github.com/Joncallim/mostlytext/commit/43d6a932fff31b85e4dc15357d6cececabe4d7a8)
reported SwiftUI state changes during view updates. This also happens
when the contents list recovers from a broken link in isolation. In an
instrumented window, each of the four model replacements across both wrap
settings triggered the selection delegate from inside the view update.
The editor's selection callback wrote the new range to SwiftUI before the
update returned. The four runtime warnings coincided with those writes.
Keep this separate from the failed Preview position check.

The coordinator should still process every native selection change, including
invalidation, navigation cancellation and frame measurement. Hold publication
of the selection to the view only during a SwiftUI update. Report the live
primary range once on the main actor after that update, while the same
coordinator still owns the text system. A later selection, including a real
click, must supersede the pending report immediately. A second replacement
must supersede it too. Dismantling the pane must invalidate its report even
if another view then uses the same text system. Keep user editing, Undo,
composition and normal selection notifications synchronous.

Test the callback order through a real hosting view, including consecutive
replacements, a new selection and teardown. Recheck the application warning
with the wrapped and unwrapped contents list and the actual link action.

## Holding the chosen section through the first Markdown layout

[The return from Preview Only](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8129447909)
still failed on 43d6a932. The restored editor ended on section 84 after
the reader chose section 80. In a separate instrumented window we ran
both restore passes before the next display. The first callback reported
the correct UTF-16 offset, 1,520. The first application of Markdown styles
then reached TextKit. At the next layout the same clip origin pointed to
offset 1,596. The editor width stayed at 395 points. In one run its
height changed too. Detecting a resize alone would miss the other
case. The hosted log cannot establish its callback order.

* A measured source restore may need a correction when the text view
  lays out the saved paragraph again. Only a restore that actually reached
  the requested paragraph can claim this correction. Leave pixel restores
  and ordinary scrolling alone. Do not pin the selection to the top.
* Use the existing editor, text layout and scroll owners. The saved
  observation belongs to one window, clip, text revision, selection and
  scroll position. Discard it when the user scrolls, navigates, edits,
  starts composition or changes the selection. Replacing the text, a new
  restore and detaching must also discard it. Check ownership again after
  layout and geometry reads. Do not delay the normal report.
* Compare the laid-out paragraph with the requested one. A displaced
  paragraph can be corrected once per observed layout change, keeping
  its inset and horizontal position. Consume the observation before
  scrolling. Keep observing only if the requested paragraph was reached.
  Coalesce requests while a check runs. Never poll for completion, force
  layout of the whole source or reschedule a frame pass from a correction.
  The editor should do no work for this purpose during ordinary typing.
* Check the real attached editor before and after Markdown styling. Require
  actual styled text, the final paragraph, original selection and exact
  source bytes. Check both first paint and a distinct theme change,
  including a paragraph near the bottom. Try the wheel, scroller and
  keyboard before and between these changes. Test that another restore,
  a selection change, replacement and teardown can supersede a queued
  check. Retain the rendered Preview check and timing limits. Time
  controls used during diagnosis stay outside the shipping test suite.

### Keep the simulated knob separate from initial restoration

The [first full run on d2bcff30](https://github.com/Joncallim/mostlytext/actions/runs/53140039564/job/164555484120)
read zero instead of 1,520 in both scrollbar cases before sending the
action. Only those cases installed a zero-frame scroller reporting a
continuous knob hit during mount. A custom scroller can also force legacy
layout unless it supports overlays. The log does not distinguish a change
in position from an unavailable text fragment.

Restore with the native control and verify the exact paragraph and
reported position first. Exercise native legacy and overlay layout during
mount as separate controls. For the two drag cases, keep the original
size and style and report a knob hit only while sending the real AppKit
action. The replacement must preserve clip geometry, paragraph and report
before the action can claim any movement. Keep the existing stabilization
bound, both styling passes, selection and byte checks. A native failure
still blocks the change. This test does not change editor scroll policy.

### A temporary bottom limit during the second style pass

The first correction restored section 104 at UTF-16 offset 1,976. After
the dark theme applied, the same paragraph moved to y = 4,101.48. The
clip could initially scroll only to 3,967. Immediately after laying out
the viewport its limit reached 4,173.5. The earlier placement had already
published offset 1,917. This happened twice in an instrumented window
with the same source and a 570-point viewport.

Forcing layout ahead of every correction let the frame contract even
when there was enough room. This moved the light theme case to offset
2,014. Resolve the mounted viewport only if the requested origin would
be clamped. Measure the paragraph and limit once more. Check the view,
revision, selection, request and scroll position again. Keep the existing
clamp when a paragraph really cannot be placed at the top. Do not grow
the document to force a destination, ignore reader input or add a timer.

### When the frame contracts first

On 47788155 all nine styling cases passed alone. With the other
149 tests in the same process the near-end case moved to offset
2,014 and then 1,881. Finishing viewport layout before the scheduled
check reproduced both offsets in three trials. AppKit shortened the
document from 4,718.11 to 4,560 points and moved the origin from
4,076.51 to 3,996.01 during the frame setter itself. The editor
mistook this adjustment for navigation.

Only a vertical contraction at the same width can account for this
movement. Require the original position immediately before resizing
and the native scroll limit immediately afterwards. Retain the same
source paragraph at that origin. Keep live scrolling, keyboard input,
movement anywhere else, new content and detachment authoritative.
Exercise both the ordinary display cycle and the earlier layout order.

### A paragraph can move while the editor reports its position

On [66edce57](https://github.com/Joncallim/mostlytext/commit/66edce5741d803899b10bd3b3728704c9610dcd2)
the [first Apple silicon run to reach the app tests](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8147167402)
put both panes at section 84 after the reader chose section 80 in
Preview Only and Markdown parsed again. The same eleven openings passed
on an isolated macOS 26.6.2 guest. Changing the interval between the
two placement passes did not explain the failure.

In that guest the hidden editor held the requested UTF-16 offset 1,520
through the reparse. A controlled theme change during the handoff made
the first report say zero. Asking TextKit to measure more paragraphs
at the same boundary gave offset 1,558 and both panes settled at section
82. Both layouts kept the same clip origin. The earlier correction
required an exact initial match, so neither installed it. Measurements
during the first report could also change the paragraph after the match,
without another text view layout callback. These are measured ways to
lose the chosen section. The hosted log lacks the callback order needed
to identify which one ran there.

Keep the existing editor and its single reading request responsible.

* Resolve a displaced paragraph before reporting the restored location.
  Bound the work to the mounted viewport and the requested fragment.
  Preserve the horizontal position, paragraph inset and real scroll
  limits. A pixel fallback gets no new source anchor.
* Check once after the first handoff as well as on later layouts. Coalesce
  these checks. A correction must not schedule another handoff.
  Navigation, selection changes, composition, edits and detachment still
  take precedence, including from inside a geometry read.
* Exercise both orders in a mounted editor. Require the actual visible
  paragraph, the reported position, exact source and selection. Recheck
  page limits, theme changes, supersession and the original rendered
  split openings. Keep timing controls and trace hooks out of the app.

Two orders identified in review need explicit coverage. With an initial
correction in place, a temporary native frame contraction at section 104
still moved the clip from 3,906.6 to its limit of 3,798.6. Returning the
frame to its full height left the first report at offset 1,919 instead
of 1,976. A second presentation change during the corrective scroll
could send zero at the same section.

Let the existing paragraph follow the native constraint during the
initial handoff as well. The active reading request owns the work until
it reports, so a layout must not start a simultaneous deferred check.
Allow one recalculation for the measurements that displaced the paragraph
and one for invalidation during the corrective move. Inspect the result
before keeping the paragraph. A real page limit must be respected even
when the requested paragraph cannot reach the top. Keep the final
visible position in that case, without continually scrolling the view.

### When a saved pixel position shows a different paragraph

On the [next full app run](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8153313527)
the editor showed section 164 while Preview still showed 178. A saved
pixel position has no chosen paragraph. Keep the editor where the reader
left it and update Preview when the text at that position changes.

In a mounted 640-heading window the initial scroll report said UTF-16
offset 3,382. Preview accepted block 178. Repeating the highlighter's
attribute-only notification after the first alignment moved the visible
source to offset 3,133 in section 164. The editor clip stayed at 6,600
points, so no bounds change reported the new text. Preview still held
line 357 at 8,855.5 points. Measuring earlier fragments independently
produced section 171 with the same stale Preview. The hosted log shows
the first discrepancy but cannot tell us which layout caused it there.

* Share the existing coalesced check after a restored editor lays out.
  A saved source paragraph may need to move the clip. A pixel-only
  restore can only report the new visible offset to the same listener.
  Never restore a guessed paragraph, replay the saved pixels, or queue
  another layout just to send the report.
* Use the same clip, window, revision and selection checks before and
  after measuring. Ignore unchanged offsets. Let user input, a new
  restore, composition and teardown retire the observation. Keep it
  local to the mounted editor, with no extra timer or document scan.
* Retain the first alignment assertion. Repeat the attribute-only
  notification after it, then require the actual rendered heading again.
  Check that the editor stays put, with unchanged selection and source.
  Exercise cancellation, source anchors and both build configurations.

The first two uninstrumented guest regressions failed on the reported
offset (3,399 versus 3,135) and the visible section (164 versus 178).
The first repair passed both but still exposed a later pixel restore as
a chosen paragraph in the navigation test. Only a requested source
paragraph should be eligible to follow a shrinking frame. Keep the
shared observation for the pixel case and give it no movement authority.

All 24 focused Debug tests then passed on macOS 26.6.2. The editor
stayed at the same pixel position while Preview brought heading 165
back into view. The four supersession checks ran with both kinds of
restore. This test uses an isolated host and does not qualify a signed
distribution image.
