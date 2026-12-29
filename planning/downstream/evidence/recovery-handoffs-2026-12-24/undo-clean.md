# Recognise the saved version on Undo and Redo

Build 9 returns to the right text but asks the writer to save it again.
This happens after a text filter on an existing file and after deleting,
saving and typing. The false dirty state can also turn a later change on
disk into a conflict. [Two installed examples](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8184025768)
extend the [save and typing design](save-undo.md) on
[c7e2e0fc](https://github.com/Joncallim/mostlytext/commit/c7e2e0fc679329d14e3c3d7aeb831d617a87282f).

## Ownership and safety

The editor currently publishes Undo and Redo through the same text binding
as a new edit. The app calls `FileDocument.edited` for both. Its intentional
contract marks even an identical user edit as dirty. A replay needs a
narrower decision. The document must still advance its version, update the
selection and text normally, and keep the same history.

1. EditorCore identifies only the final Undo or Redo notification from
   this text system. Pass the reason with that single binding write. Do
   not infer intent from timing, total edit counts or key equivalents.
2. The document window uses its own live workspace. Keep ordinary edits
   and composition on the existing path. Preserve dirty or conflicted data
   during an active save, migration, close or unresolved external decision.
   A different window cannot authorise cleanup.
3. FileCore may recognise a return to an available file only against its
   last accepted revision, with exact contents in the document's encoding
   and BOM. Ordinary Swift string equivalence is insufficient. Keep
   untitled, missing, unverified or conflicting versions protected.
   Use no synchronous disk access and no extra work per ordinary keystroke.
4. Use the same ordered recovery removal as an accepted external match,
   with the resulting document version and recovery lifetime. Preserve
   newer edits, retry on failure and keep session and close checks. A
   replay never writes to disk, advances the accepted revision or resets
   the editor. An actual disk change still belongs to the monitor.

## Verification

Extend the mounted saved-deletion regression first. Check dirty state in
both directions across Save and Save As, including typing during the
write. Verify the earlier and later text, caret and disk contents. Exercise
the versioned recovery path and a subsequent edit. Add focused FileCore
cases for bytes that look alike, alternate encodings, conflict, a missing
file and untitled text. Keep the no-op edit test.

Use the committed package lock and serial Swift Testing. Exercise the
native window on macOS 26, including the Commands menu, a fresh edit after
a replay, close, reopen and an external replacement. Keep the installed
failure separate from the development build. Stop and review any case
that requires changing conflict policy, history grouping, file formats,
disk authority or the session schema. No new settings, permissions,
display strings or release artefacts are required. Repeat the installed
paths on the next signed candidate.

## Save in progress

A bounded attempt held the writer after baseline verification. Editing and
reverting to the submitted text published a newer recovery copy. Releasing
the writer installed version 3 over version 4, kept the old recovery and
refused the first new edit. All four assertions failed in
`undoToInFlightSnapshotRetiresRecoveryWithoutRollingBackItsVersion` on
`4474cb75` with the new test. The existing in-place Save path must use the
same monotonically increasing version as Save As when later edits return
to the submitted bytes. Keep the guarded comparison against the accepted
revision, latest save and exact text. No new disk read or write is needed.

The same test also delays the intermediate draft until after one failed
removal and a successful retry. The unversioned retry let the old edit
recreate a discarded draft. The retry now uses the buffer, version and
lifetime captured by the initial cleanup. The later edit must still write.
