# What can act on a document at release time?

The baseline for the fresh #8 review is main at `5a8ae576` with the pending editor, update and language branches combined in a private worktree. The combined source is `44bcc882a3d7f8a9278d589067a470ba2ff56194` (tree `8bb151f39d41773c745822588d2bf2b0aeb56c2f`). This is a source review and an engineering rehearsal. The public candidate remains separate. See the [reopen controls](evidence/session-reopen-2026-12-23/README.md) for the earlier changes to restoration.

## Admission of installation state

The JSON scanner deliberately distinguishes keys by their UTF-16 sequence. A Swift dictionary of strings considers some such keys equal. Installation admission at the review baseline assumed the two definitions of uniqueness agreed. Try composed and decomposed keys in a session, the sidebar filter, recent folders, recent documents and the recovery ledger. Run each potential trap in its own guest process. Keep the original bytes and reject an unsupported session on both the read and write paths. Reject unknown structured preferences before relocation. Do not reinterpret malformed JSON records as opaque bookmarks. Keep old binary bookmarks intact.

Limit the change to admission. Match object keys by their exact decoded spelling, including re-encoded comparisons. Preserve the schema, salvage policy, user-facing JSON parser, formatting and diagnostics. The normal JSON fixture containing both names must still succeed. No added access to files or migration decisions.

## Passive Quick Look

Extend the existing raw omission fixture with wrappers emitted by the passive renderer. When omissions are the only content inside quotes, headings or lists, return the existing escaped source. Check metadata, nested formatting, a visible sibling, rules, code and images. Stay within the existing one-pass bounded scan of trusted generated markup. No browser, DOM round trip, new fetch or second Markdown parse.

## Pending document operations

* Before renaming from the sidebar, identify what is being moved. A delayed callback must never rebind a tab for a newly created file at the vacated path. Exercise replacement and recovery alongside normal file, folder and case-only moves and cross-window updates. Keep the retained root and its existing guards.
* A folder hit must still refer to the searched text as well as the correct object. Test a dirty open file and an in-place edit before opening. Preserve dirty bytes and selection on rejection. No automatic replacement or reset of the view.
* A succeeded Save As starts a different file binding. Remove the previous file's conflict only after the write and the binding change. Preserve the banner on failure and exercise a real new conflict.
* Keep the live export lease strict until the approved directory is acquired. Compare a held access opening against replacement at the same path, a Save As while held and the existing post-freeze snapshot control. Keep output exclusion, cancellation and local resource restrictions.
* Match command activation and wait to the focused live document, including a no-file invocation. Preserve window reopening. A text filter accepting only a single selection must refuse ambiguous multi-selection before sending or applying anything. Exercise both orientations including an empty primary.
* On a second failure of the secured HTML preview, require a visible fallback. Retire only the affected load, preserve folder permission and stop automatic reloading at the existing limit. Keep ordinary Preview and stale callbacks isolated.

The [integrated review and guest evidence](evidence/document-ownership-2026-12-23/README.md) record the failures, repairs, unsuccessful controls and proof limits. The earlier signed and hosted failures remain separate. The review does not change release scope, permissions or publication status.

### Additional directory comparison

The sidebar reader also receives lexical paths from a directory listing. Exercise the same two spellings as distinct entries supplied to the rescan diff, including the removal of only one spelling. Keep folder path hints separate from file identity. A synthetic listing does not establish which volume formats can store both names.

The first fixture used the public URL initializer. Foundation converted both paths to the same bytes. That fixture stopped at its distinct-path prerequisite and never reached the diff. The actual reader retains both names but the lexical URLs still collapse. Treat an ambiguous listing as a retryable read error before presenting or operating on those rows. The public diff should invalidate all entries when given ambiguous input directly. Choosing either name for display could point an action at the other.

### Who owns a completed move

The sidebar can finish moving an item before the directory refresh returns. By the time it updates open documents a new window can already be editing a different file under the old name. A wrong association can redirect the next save or attach the wrong draft to a session. Holding the notification after an actual move makes this order reproducible without depending on the speed of Finder.

Capture the source object and recipients before requesting the move. Use the same preparation for inline renaming, row drops and root drops. On delivery, match the object at its destination and the original tab and recovery lifetime in each live window. Changing draft text while the filesystem works must not by itself disqualify the same tab. Keep the existing recovery migration and its change checks across suspension. Never reassign a later tab, window, root request or recent folder just because it has the old pathname. Keep the external monitor's separate move path.

If a rescan rejects two names that collapse to one path, revoke operations begun before that observation even if a new listing succeeds immediately. Keep the watcher alive for the successful listing. The held destination read exercises the interval between source validation and disk mutation.

### Export resources before the first render

A user accepting an HTML or PDF destination must not export images from a different folder that later appears under the saved document's path. The [ordinary export decision](live-export-document-protection.md) allows a later Save As only after the app has taken ownership of the original source, presentation and directory access. Output protection must remain active across this interval.

Keep the strict document lease during the directory open. Compare the original parent identity recorded at acceptance with the descriptor acquired off the main actor. Decline a substituted directory before parsing. If there is no readable source directory, preserve the existing no-resource handling. Only promote the ordinary lease once the inputs are held. Retain the separate validated-export policy. Exercise a real replacement folder, a same-tab Save As and folder change during acquisition, then recheck replacement of the destination, later Save As and closure during parse. Preserve user bytes and release the output registration on every refusal.

### Revalidate the recipient at publication

Opening the destination during a delayed delivery gives that editor priority, including a clean source with no migration to detect the collision. Check other tabs and windows before allocating the replacement and just before applying the batch. When the moved object changes during recovery migration, use the existing stale-source reconciliation. Keep edited text in its original tab under a fresh lifetime. Save that session before acknowledging the redirect and retiring only the abandoned destination lifetime. Never publish an older snapshot over a tab that changed while rolling back a failed batch. Capture the grant and original folder object for each matching recent child. Keep the bookmark itself when moving its display path. A new child at the same relative path gets no new permission.

The export parent observation belongs before the panel, off the main actor. Check the original command before and after observing the directory. Check it again when the user chooses the output. Keep the directory descriptor and the current permission checks at acquisition.

### Folder access when adopting an installation

A matching path is insufficient to issue a new bookmark. Check structured recent folders, files and per-tab aliases while copying a development installation. Require a resolvable bookmark and the same underlying object before passing a label to the existing managed-state mapper. Keep opaque records and unresolved or displaced grants unchanged. Do not start security-scoped access, present a chooser or mount a volume for this comparison. Reuse the existing destination containment checks. Test both a legitimate managed copy and a new directory under an old name.

For a failed batch rollback followed by a failed session write, verify the last durable session with a new recovery actor. Keep its original redirect usable. Reuse a verified forward copy where it survives and keep failure after removal distinct. The multi-tab store is exercised separately from the app, whose windows normally hold one document each.

A guest check of a moved folder on 23 December returned the replacement at the old path with a stale bookmark. Once the replacement was removed the same bookmark returned the moved folder, also marked stale. Therefore migration refuses stale grants. At ordinary startup, store volume, file identifier and creation date in new folder bookmarks. Only refresh a stale folder bookmark when the saved identifiers still match the resolved folder. Keep older unverifiable data and display names for reauthorization. Verify restoration and Recents with both displaced and reused names, including a real moved folder and a working alias. Maintain the same optional data format in sessions.

### Editing a rescued draft

Reading the previous draft can succeed even though its old recovery lifetime is retired. Require a second edit and another restart under the original path. Keep the launch read free of writes to draft ownership. The existing on-load ledger repair still runs. A redirect proves where to read, never who may write to a different document. Follow a chain returning to a current source lifetime. For a draft reached at a different ID, give the recorded source a fresh lifetime only when it can do so without claiming another owner's recovery. Keep the earlier session usable on a second failed session write. Write and verify the new draft before changing its recovery redirect. Preserve the different document's bytes and reject delayed saves from a stale owner.
