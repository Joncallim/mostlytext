# Give Undo a stop at the version written to disk

A writer who deletes a letter, saves the file and types at that
position should get back to the saved text with one Undo. A second
Undo should still undo the deletion. Changing the file name, using
a different encoding or waiting for a slow disk must not put the
saved version out of reach. The risk is breaking someone else's
typing group, ending composition, or discarding earlier history.

## What failed

[The first keyboard observation](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8088173465)
used the ordinary Release app from `73bc15ad`. In a 1 MiB document,
deleting the a at offset 3, saving and then typing c made the next
Undo reinsert a. The saved file did not contain either letter.
The recovery draft matched the old text with a selected. The
original accent sequence had the same result. The isolated accent
sequence in a new process worked. This extends the [draft and Save
As design](README.md) and the [line history checks](../document-save-2026-12-23/mixed-selections.md).

## Ownership and failure handling

AppKit can treat a deletion and a later insertion as one replacement
even across event groups. The proposed test holds those events apart
and uses the real editor, binding, file writer and undo manager.

* Workspace identifies the tab that owns the snapshot by document,
  recovery epoch and path. The window maps that tab to its existing
  editor. A save cannot create or focus a view. Another window or
  the newly active tab must never supply the target.
* Separate typing when the snapshot is accepted, before waiting for
  disk work. Save As can suspend even to check the chosen location.
  A completion callback would be too late for the first later edit.
  An attempt that eventually fails may separate two typing gestures
  but must never register an empty operation or drop history.
* Keep the editor's existing undo manager. Do not insert text, change
  selection, commit marked input or group operations across a wait.
  No changes to destination authorization, file writing, session
  format, conflict resolution or recovery retirement.

## Test boundary

Start with two separate input events and an explicit Save between
them. Compare text, selection and disk bytes through both Undo steps
and Redo. Exercise Save As, in-place Save, editing during a write
and a no-save control. Check the original ordinary keyboard sequence
including the cancelled accent. Preserve first results separately.
