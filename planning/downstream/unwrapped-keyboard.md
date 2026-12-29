# Keep an unwrapped keyboard selection on screen

This amends the [large-file reading design](evidence/hidden-editor-2026-12-24/unwrapped.md)
for [#6](https://github.com/Joncallim/mostlytext/issues/6). Follow
[Release Hardening §12](../RELEASE_HARDENING.md#12-test-evidence-and-flakiness-policy).
The installed [build 9 report](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8188098120)
is the baseline. Keep its signed result separate from subsequent test builds.

## Reproduction

In Split with line numbers and wrapping off, open the 5,950-byte plain
text fixture in the report. On row 13, press Right to move past column
94. The insertion and the next selected character move off the screen.
At both 1× and 2× the editor ended at x = 524. The insertion was at
666.4 and the horizontal scrollbar was at its limit. An insertion at
the end also changed the expected bytes outside the visible region.
Undo and Save preserved the fixture. Restoring one selected character
at the end missed it, while restoring the collapsed caret succeeded.

## Ownership

EditorCore already has a bounded way to reveal a saved insertion on a
visible row. Test the hypothesis that normal keyboard input hits the
same frame limit, without the saved request. Reuse only the horizontal
geometry and its synchronous ownership checks. A user keystroke belongs
to the active, attached single-selection text view. Use its new primary
range and the moving end of an extended selection. Check available
space after accounting for the ruler and scrollers. Allow the frame to
grow to reach the measured segment. Preserve the vertical reader and
a newer movement. No delayed recentering, full document layout or
change to the text container origin.

Session restoration may also reveal the start of a nonempty selection
if it is on a visible row. The exact saved selection still owns that
request. A hidden row, Preview navigation and reload do not request a
horizontal move. Do not take over the mouse, marked text, secondary
carets, typing attributes, command routing, editing, undo or persistence.
No change to the storage format, dependencies or public copy.

## Acceptance

Use real hosted views, both scroller styles, actual keyboard events and
an independent screen-space insertion measurement before and after a
keystroke. Compare the UTF-16 selection, source, undo, settled x and y
and a subsequent manual scroll. Include nonempty restore, the existing
wide Unicode controls and saved positions 4, 34, 54 and 60. Check the
large document and ordinary app paths. If this regresses reading,
composition or typing, hold the change. Reverting needs no data repair.
Keep signed acceptance open until the installed build includes the fix.

## Implementation and checks

The text view records one synchronous keyboard action. Shared column
geometry now follows the moving end or the restored start, subject to
the current window, selection and revision. Replacement, composition
and newer navigation can revoke that authority even without a visible
change in position. The bounded paragraph lookup remains
the first check. When it cannot establish the last row, inspect only
existing layout within the clip, stopping at the requested row or 512
fragments. The insertion still has to be vertically visible. No change
to the 65,536-unit limit used for highlighting and reading.

The first attempt to use the reported viewport failed all three long
row controls. At key time, TextKit reported the empty range 0 to 0.
The first and second rows already had layout at y = 0 and y = 19.2.
The fallback uses those measured fragments without requesting layout
of additional paragraphs.

The mounted reproduction measured hidden glyphs independently of
AppKit's empty input rectangles. Extra controls caught superseding
input and a second visible 65,537-unit row beyond the paragraph walk,
including after a long first row. The word extension keeps its exact
upper endpoint while accepting either native lower anchor. A direct
selection transition checks the opposite-anchor case independently.

Keep the wider Debug run's first missed Preview stabilization on the
Split → Preview Only → Split path in the record. The last position was
in range. It does not prove the required stable interval. Check both
the unchanged executable and the final branch separately. See the
pull request for configuration-specific results.
