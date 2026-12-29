# Move files from the sidebar without opening them

## What failed

On [private build 9](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8196141556)
at `c7e2e0fc679329d14e3c3d7aeb831d617a87282f`, a drag from Other to Under
left the file at its old path. A drag in the other direction also failed.
In the disposable macOS 26.6.2 guest the system drag pasteboard stayed at
the same generation during both gestures. Using the same input on a Finder
row did change the generation. We also need to check that dragging from
Finder into the sidebar copies the file into the right folder.

This is the input path for [#17](https://github.com/Joncallim/mostlytext/issues/17),
including the refresh in F18. A passing model move cannot prove it. A
controlled window compared the same item type in a stack and two lists.
The original row worked in the stack. In both lists the row tap gesture
prevented dragging. Removing just the gesture restored delivery. Taking
away just the context menu or a drop type failed to do so. Moving the tap
handler after the drag modifier still failed.

## Ownership and limits

Keep the selectable list, its keyboard commands and accessibility structure.
Have the existing row publish its typed item through an item provider when
the drag begins. In a controlled list this allowed the same click gesture
to coexist with dragging in both modes. Give a row and the root header
one destination each. On this Mac the two stacked destinations received only
the first type. A single importing type received both the app item and
a Finder file URL. Preserve the typed distinction through publication.
Never turn a refused internal move into a copy.


A completed click opens a file according to the existing preference. Starting
a drag must leave the active document alone. A directory still uses its
disclosure control. Renaming and right-clicking must work independently.
Keep the same in-process item, per-row lifetime and root and source checks.
An external file must use the copy path. Keep `SidebarMove` responsible for
rebinding open files, preserving their edits, and coordinating pending saves.
Keep filesystem work and index refresh in the existing model. Stop if the
fix needs new write permissions, weaker move checks or a change in storage.

## How to test

Start with the disposable workspace outside the personal profile. Open a
seed document. Drag a file with Unicode and CRLF text into a sibling folder.
Verify the source disappears, the destination has the exact bytes, and
the seed remains selected. Check Quick Open, a second drag, a name
collision, a Finder copy, the context menu, inline rename, Return and both
click settings. Check a file that is already open with an unsaved edit.
Verify the current path before saving and reloading it. Run the owning
index, file-tree, save and folder navigation tests and check the UI source
inventory. Keep failures on the signed app separate from the development
build and repeat the journey on the next signed candidate.

## Keep Return with the row that was clicked

A second control started with the editor focused. Clicking the name
of another file left the editor focused. Return appended a line to the
open draft. Clicking the narrow outer margin of the same row and pressing
Return opened the intended file. When the drag source owns the hit area,
a completed single click must still select the item and focus the list.
Use the existing list selection binding. A drag must never count as a
click. Do not take focus from a rename field, change the gesture for a
single-click opener, or make disclosure buttons open documents.

With the editor focused, click another filename and press Return. Check
the active document and the previous file. Exercise arrow navigation and
the context menu from that row, then repeat both kinds of drag.
