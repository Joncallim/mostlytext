# Moving to the first and last lines with the keyboard

## Owner summary

Command-Up and Command-Down should leave the insertion fully visible.
The first or last heading and the code around it should regain their
colour, even when the layout changes after the last scroll notification.
The signed app stays on hold until the combined repairs pass in a
replacement. This work does not change file formats, parser limits,
Preview navigation policy or the 1.0.1 timing target.

## Evidence and design

Start from the [current main](https://github.com/Joncallim/mostlytext/commit/2fedf1df257c19fa0ea4fb44f0b049bd52acb638).
The [ordinary app observation](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8233722077)
also included [the opening changes](https://github.com/Joncallim/mostlytext/pull/511),
[the paste and Preview changes](https://github.com/Joncallim/mostlytext/pull/512)
and [the final redraw changes](https://github.com/Joncallim/mostlytext/pull/514).
The app's animated jumps tell the highlighter when layout settles.
Native document movement only got the ordinary scroll notification.
In a controlled run, withholding the final notification left the
destination plain. Restoring the same text with Undo could make the
heading coloured again. A separate trip clipped 11.06 points of the
last row without a final line break.

Keep the command in AppKit. After the native movement, verify the
selection, active document, editor, window and focus before using the
existing reveal operation. Measure the actual insertion segment. Notify
the existing highlighter about the final position while the same move
still owns the result. Typing, composition, a newer navigation, a
different selection, losing focus and detachment must win. Avoid a
second selection change, a delayed scroll, a new highlight owner or
manual colouring. Ordinary arrows and selection extension should keep
their existing behaviour.

The first correction used the same short protection as Paste and
Redo. A mounted comparison of seven layout and cancellation orders
showed why this is insufficient. Only Command-Down followed by a
height pass and a late style contraction failed. The final insertion
ended at 178048.06 while the visible area ended at 178043. Keep the
measured row under the same rules as a direct jump. Use the captured
selection to check focus and horizontal placement in both cases.
Changing the document, selection, clip, focus or presentation retires
the measured row. Paste and history retain their existing lifetime.

## What to check

Exercise the moves without a last bounds notification. Inspect colour,
text and the insertion rectangle at both ends. Cover cancellation and
an unwrapped editor. In an ordinary Release window paste mixed Markdown,
Undo and Redo, jump repeatedly in both directions, type and undo again.
Repeat with and without a final carriage return and line feed. Compare
the file bytes, full glyph frames and actual screen pixels. An empty
accessibility selection reported coordinates a line too high in the
observed window. It cannot establish visibility on its own.
