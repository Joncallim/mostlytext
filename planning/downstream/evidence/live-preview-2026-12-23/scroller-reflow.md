# Caret reflow with an auto-hiding scrollbar

## Change in the design assumption

The [package job](https://github.com/Joncallim/mostlytext/actions/runs/51390912334/job/158784977916) failed nine expectations on `3395086cf1512318420cb4e61c34702877e71756` with the [notification fixes](repeated-insertion.md) already in place. Keep this separate from the deferred highlight latency target. A visible edit must stay on screen regardless of the user's scrollbar preference.

The previous measurement assumed that an unchanged reader position meant an identical clip rectangle. With legacy scrollbars and the editor's normal auto-hide policy, TextKit temporarily reports a 284-point document under a 290-point clip. AppKit hides the vertical scrollbar. In a mounted guest trace the clip changed from 533 to 550 points wide at the same origin (−59, 0), with the same height, focus, insertion and revision. The old rectangle check refused the correction. Keeping the scrollbar visible left the same short document and a stable width, and the repair ran. This reproduces the failure locally. The hosted log contains the final range and caret assertions but no scrollbar trace.

## Boundary and proof plan

Keep the one existing edit anchor and the single settled coverage check. Require a visible insertion at capture, the same edit, storage, parse and presentation, live responder and clip, unchanged selection, and no intervening navigation or composition. A width change alone can accompany vertical reflow. Remeasure against the current geometry and constrain the final correction against the live document. A width change must never authorize a horizontal jump. Any new scroll, focus loss or other owner invalidation still wins. Keep the exact geometry requirement for applying styles. No new timer, forced scrollbar setting, full-document layout, change to the editor's text or release threshold.

Exercise ordinary and wrapped edits under legacy auto-hide in the real mounted editor, including explicit same-origin reader navigation and focus departure. Retain the previous scenarios, original selection, source fidelity, stale presentation and repaint checks. Use a separate before and after run and preserve the unmodified first hosted failure.

## Narrower implementation after the failing control

The mounted regression at [cc9d3f95](https://github.com/Joncallim/mostlytext/commit/cc9d3f953a8de31e4c0ef326a78d79f7591a65ae) failed on the unmodified product in both positive cases. A diagnostic allowing width differences still failed and moved the clip sideways. The scroll view constrained the request against the short frame. Reject that approach. Keep the original exact bounds checks, including real window resizes.

TextKit calls the text view's frame setter directly, bypassing the editor's existing height meter. For an already visible and measured insertion with an auto-hiding legacy scrollbar, retain enough height to keep the clip scrollable during that one redraw. Limit only a reduction at the same width and never exceed the existing frame. Do not request layout from inside the frame setter. Use the existing weak request and its lifetime. No persistent minimum size or additional ownership.
