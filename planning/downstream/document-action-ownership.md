# Document actions that cross a suspension

[Issue 17](https://github.com/Joncallim/mostlytext/issues/17) covers folder
and document identity (F18, F19 and F21). [Issue 8](https://github.com/Joncallim/mostlytext/issues/8)
also requires E14 command targeting. This amendment to the E14 and E22
implementation plans starts from main `8c8548a3594fddc9fb997e16395c2f745c73c471`.
The remaining risk is between choosing an action and using its input or result.

- Capture the selected document window, tab, editor, revision and selection
  synchronously. Menu and palette actions use the same admission test. Check
  ownership again before a filter can read or send text, including after a
  change of focus. No marked text, detached editor or retired owner may start a
  filter. Keep per-tab cancellation, one undo step and result checks on return.
- Preserve the bookmark's object and its lexical alias for Open Recent. Check
  the selected identity when entering the existing document queue, after load
  and before focus, presentation and recent-list publication. Reject a loaded
  revision belonging to another file even if the path has changed back.
- A delayed workspace action belongs to its controller, root request and
  physical directory. Reuse existing checks at row activation, open admission
  and delayed reveal. Carry the selected row through to the destination. No
  ambient-window fallback when the origin disappears.
- Outline interaction must bind to the completed source even for canonically
  equivalent spelling with the same UTF-16 length. Never normalize editor text.

Use the existing coordinator and model owners, with no new access grant,
persistent fields, dependencies or UI strings. Exercise real file replacement,
continuation boundaries, a real marked range and a local command with an
observable launch. Keep the normal alias, selection, undo, navigation and
two-window cases as positive controls. Run the integrated tests on isolated
macOS. The signed GUI matrix remains a separate check.

## Rechecks during suspension and byte copying

The first integrated review found that URL equality at the beginning and
end of an action leaves room for a different object at the point of use.
Record the directory selected when a root request is issued. Require the
alias and its access path to identify that directory together whenever
the tree or index would be installed. An already open tab must not acquire
a folder from an action whose owner changed during the rebuild.

The document byte reader must compare the object actually read with its
path observations. Keep the two-attempt limit, regular-file checks, decoding,
owned bytes and existing error contract. Use the descriptor reader already
used by folder search. Exercise a same-size replacement restored before
the final path check. This test covers object identity, with no claim of
locking out writers. Refuse an already cancelled process before starting
it as well as cancelling a running process.

## Restoring a session when a draft is unreadable

A recovery record that cannot be read is different from a record that
does not exist. This matters for untitled documents, documents with a
readable file and documents with a missing file. A restore that skips
the record can later publish a shorter session or reuse the epoch for a
clean document, even if the original bytes survive.

Read the drafts referenced by the admitted session before creating any
normal launch owner. Use the existing installation retry and quit paths
if a read fails. Give the coordinator the same session, recovery actor
and recovered strings for either launch mode. Do not validate a read
and then fetch the bytes again under a different owner. An absent or
properly retired payload retains its existing meaning. Do not open an
unreferenced draft or scan every payload for the current format.

The standalone tab store and direct coordinator restores must also hold
publication on a failed read. Retry must use the untouched record, tab ID
and recovery lifetime. No partial restore may acknowledge pending moves or
retire a stale copy. Preserve legacy lookup and migration redirects, with
an explicit distinction between an absent path and denied access. Test
both launch routes, blocked save and quit, retry, unchanged session bytes,
and exact draft content including a leading byte order mark and CRLF.

## A launch session has one owner

The command server may start while Welcome is open. Installing its listener
must not consume a saved session on its own in that state. Individual
commands still wait for recovery before opening documents. If a command
does arrive during Welcome, a later full restore must wait for that work,
restore only outstanding clean files and skip paths the user already opened.
Never rebuild a second editor from the on-disk session after its launch
snapshot was consumed. Preserve the existing CLI endpoint, trust, deadlines,
Welcome choice and normal Finder launch behaviour. Test early settlement
and ordinary dismissal together.

Recovery discovery for an epoch-less record is limited to actual legacy
filenames and the supported UUID spelling. A Finder backup in the same
directory is neither a candidate draft nor a reason to block startup.
A rejected folder request must finish as an empty, idle tree unless a newer
request already owns it. Exercise a second, valid selection after rejection.

## Outline and Preview navigation

A navigation command belongs to what the reader saw. Keep the parser and
current text system as the owners. Bind Markdown actions to the displayed
document, completed parse and exact live source, and discard a pending
action on a rebuild. Observe JSON analysis publication independently of
canonical string equality. Refuse jumps into a replaced tab or a marked
range. An editor-only selection and the Preview jump must use the same
validated parse. Preview-only navigation must still work without a mounted
editor.

Focus Outline must clear a prior file selection, reach the visible list
even when just revealed, and choose a visible heading or JSON ancestor.
Return in a rename field still belongs to that field. Keep the existing
local-file authority and same-document checks. The five declared Markdown
suffixes, including `.mkdn`, must all take the same in-app link route.

If a command and the end of Welcome overlap, restore each remaining clean
file through the same per-file queue as Open. Use the admitted tab identity
and refresh its clean backing file without another draft lookup. Do not keep
a second copy of dirty data. A queued CLI wait must bind to the editor that
actually opens. Preserve settlement for ordinary launches. A listener that
starts while Welcome is waiting transfers no authority to a request until
the request itself has settled recovery.

## Interleavings confirmed during review

Atomic replacement changes the key used by the file queue. Recheck for
a live document at the end of a read and after any folder suspension.
Only one window may be published. A user close retires a tab as an attach
or activation target even if another operation still holds its window.
Resolve earlier restored tab IDs against the live controller list.

Key initial analysis by tab, recovery lifetime and format. A Save As can
preserve the tab and every source byte while changing the result's owner.
Check that owner and the same parsing session after suspension. An older
task must never clear a newer format's outline.

[Regressions, run identities, review and limitations](evidence/document-actions-2026-12-22/README.md)

## Keyboard focus when the split column is hidden

An installed control showed selection without keyboard focus. After
revealing a hidden sidebar with Focus Outline, Down and Return changed
the editor. With a visible sidebar, the same operation selected a heading.
Exercise the split transition and inspect the real window first responder.
A request may be consumed only by the intended list as it becomes usable.
Retire it if the user chooses another control, hides the column, starts
renaming or closes the document. Preserve the active window, selection,
composition and source. Do not send synthetic Return events to the editor,
insert fixed timing delays or scan unrelated application windows.

## The first keystroke and the initial status display

An installed guest found three gaps while changing settings. A new
managed document could ignore typing until clicked. The status bar
reported line 1 while the caret and the next typed character were on
line 11. The Editor pane could open with no current font in its picker.

Keep the window and document lifetime checks for New Tab and New File.
A newly requested empty editor should receive typing once, when its
own document and text view are ready. Delay or failure in creating a
recovery lifetime must never redirect typing to another window. A new
responder, changed key window, Preview-only layout, closed document,
superseded request or active composition takes precedence. Do not
refocus on restoration, an ordinary tab switch or later relayout.

Read the actual primary selection for an initial or remounted status
bar. Keep caret-only invalidation without copying the document. Keep
the stored font family and size even if the Mac must use the system
monospaced fallback. Always offer the system family and identify a
missing preference without silently writing new preferences. Changing
the preview default should describe the tabs it affects. Preserve
explicit per-tab overrides and existing file encodings.

Two held sequences exposed gaps in the initial focus fix. Before the
editor exists, ordinary typing is not a navigation choice. Reject input
during the visible creation state without saving raw events or sending
them to a different view. Once the editor is attached, allow it to
receive that event normally. An explicit navigation choice or an active
text responder still wins. Retire outstanding focus on a Preview Only
command and check the effective layout again when applying focus.

A separate ordinary guest run cut the first letter off a new tab.
For a faster controlled reproduction, a local trace recorded only
state and monotonic timing. Two keys reached an empty placeholder
before recovery published and three reached the correct editor.
Window construction and native tab layout were both ahead of the
initial request for a recovery lifetime.

Begin the existing asynchronous recovery operation before presenting
the new window. Initial presentation should already see the creating
state or the admitted document. Never synchronously wait for storage,
manufacture an epoch, attach edits to another document or record raw
input. The recovery barrier, late close, cancellation and explicit
navigation remain authoritative. Verify a genuinely held operation
separately from ordinary fast typing on the installed app.

Starting recovery in the same main-actor turn before presentation passed
the ordinary sequence but still lost fast input, including all five
characters in one trial. Run the existing creation concurrently with
the native tab or window presentation. Consume a completed lifetime
without a second unneeded dispatch. If the user types after admission
but before the view has mounted, complete the new window's initial
layout before routing that event. A blocked or refused ledger must
still never admit input to the old editor.

## A Finder open that completes after New Tab

An installed launch with eleven pending drafts sent the next word to an
older file request, even though the new tab had been created first. The
same key sequences worked once startup settled. A request queued behind
restoration or a disk read must still open its file exactly once, without
taking keyboard ownership from a newer New Tab or New Document.

Capture the coordinator's new-document sequence before yielding to launch
work. Keep it for the whole file batch and check at the existing window
admission points. If a newer creation has a live key document, keep that
document in front. A subsequent explicit Finder open may select its file
normally. Keep the file queue, recent-file and recovery owners unchanged.
Hold restoration deterministically and check real input, both new and
already open targets, activation by a subsequent request, and on-disk bytes.

In a second control, releasing a real unsaved draft before the older
file request also redirected typing. The frozen launch session predates
New Document. Restore all its windows in order before the newer key tab
without selecting them. Keep the prior active-tab rule when no newer
document has taken the keyboard. Check both launch modes with a dirty
draft and a requested folder. The newer document must not acquire the
folder.

Welcome can defer the clean files while a command admits the dirty
drafts. A later Start Writing action owns typing through every deferred
read and the final selection, including when the previous active tab
was dirty. Apply the same ordering at both steps.

The generation must identify a live window created after the request.
If the newer window closes before the read completes, an older editor
that happens to become key must not block the requested file from
coming forward. No generation or key is persisted across launches.

## An early menu command must not replace a pending session

The integrated review identified a separate ordering. While Welcome is
visible a keyboard command can create a real document before any
launch tabs have been admitted. The empty-snapshot guard cannot protect
the original recovery references if the next session already contains a
new document. Opening the file of an old draft can also load the clean
disk copy before its recovered editor exists.

Keep the frozen records authoritative until admission. Serialize opens
behind the existing restore before entering a per-file queue. A new
document or another live editor must never publish a partial session
over pending drafts. Keep the empty-session no-op, publication ordering,
explicit-save failure semantics, active editor and Welcome deferral of
clean files. Test both autosave and Quit, real re-read of recovery,
direct menu open and a held launch grace period. Never count an
unreferenced recovery payload as a successful restore.

Admitting the drafts before a nonempty save preserves both drafts, but
a clean tab waiting for Welcome dismissal still disappeared on relaunch.
Retain the original clean records in the deferred set until their own
windows take over. Remove each record when admitted, including direct
menu opens. Invalidate in-flight snapshots on a handoff. Preserve the
existing reread from disk before showing a deferred clean file.

## Bookmarks and rows after a directory link changes

The independent integrated review also found two places where a path
could be resolved again after the user had chosen an object.

- Save a workspace with an alias to A. Keep the alias unchanged in one
  run, and point it at B in another. The session may preserve A or drop
  an invalid association. It must not create a new bookmark for B. Keep
  the original alias when it still belongs to A.
- Within a stable root, point a subdirectory link at a different tree
  with the same relative file. Keep the displayed result constant while
  a document open is pending. Compare the indexed parent, selected file
  and loaded file at admission. Cover both Quick Open and folder search.
  A stale request must not open another document, record it as recent,
  or deliver a deferred selection. Keep normal link traversal and
  in-editor range clamping.

Reserve the file destinations in the unconsumed, currently admitting
and deferred session. Use the same destination guard as a second live
window. A Save As during Welcome must not take a file over before the
old owner has even appeared. A successful rename into a deferred path
transfers that record to the live document. Compare original disk
bytes and recovery IDs and re-read the saved session. Retain ordinary
Save As for an unrelated path.

For session bookmarks reuse the root request's selected object during
setup, then the applied tree's selected root and access path. Check the
bookmark itself resolves to that object. When neither is still valid
omit the association. Closing a folder must not revive its old bookmark.

Two different parent directories can contain hard links to one file.
A matching file ID still does not validate a search row or a delayed
selection. Carry the indexed parent on published search matches,
retain the original choice during editor layout, and compare both
identities on the selected row only. Keep index ranking free of per-row
filesystem access.

## Resource and ownership checks after the integrated review

Large valid documents must keep their authored bytes and a usable editor.
The outline and Preview must not multiply a long source fragment by the
number of nodes or links using it. Saving or opening another document
must not let a second editor claim the same file. Quit must preserve
accepted drafts and omit rejected ones.

* JSON labels, node counts, offsets and hierarchy remain complete. Limit
  each generated outline ID to 128 ASCII bytes. When extending a path
  would exceed that, use a reserved prefix and a deterministic digest of
  its unambiguous ASCII representation. Object segments encode exact
  decoded key bytes. Array indexes use a separate syntax. This identity
  is local to the UI. It has no file or editing authority. Test the
  aggregate ID storage, distinct keys, alternate escapes, deep paths,
  collapsed rows and sorting with small, real parser inputs.
* Bound reference definitions replayed by a Preview plan as a whole in
  addition to the existing per-block limit. Excess blocks retain their
  authored source without silently dropping links or math. A later small
  block can still use the remaining allowance. Never truncate a prefix.
* A native input method can own an existing range while the text stays
  byte-identical. Check for marked text at heading and equation actions
  and deferred selection, independently of source identity.
* Claim a Save As destination before the first suspension, through
  publication of the new editor owner. Check pending opens as well as
  live windows. Respect existing conditional writes, retry and recovery.
  Prove both orders using a held completion rather than a race by timing.
* Only the admission writing a staged command may add that hidden draft
  to its candidate session. Validate its right to accept the command at
  the last synchronous write. A termination save must never publish an
  unaccepted pipe. Exercise both a suspended admission and a successful
  one across real session and recovery stores.

These constraints apply to the affected paths regardless of the deferred
edit-to-highlight measurement. They do not authorize changing the feed,
publishing a binary, dropping existing release tests or weakening the
external writer checks.

## Update consent and launch order

Private build 6 opened its second-launch update consent window before
restoring the sample document. The restored window covered consent.
Minimizing the document exposed the original unanswered prompt. On
decline the update domain recorded automatic checks off, no profile
upload and the prior launch. Preserve those choices and keep the existing
update configuration and manual command.

Start the update controller once after Welcome, startup document opens
and scheduled restoration settle. Wait on the work that places windows,
including Finder requests admitted during restoration. Do not extend
the grace delay or hold up file opens for update work. An accepted Quit
must suppress late presentation. Exercise the order with held tasks,
then check normal launch and the real consent window in an isolated guest.

### Recovery and retry boundaries

A failed synchronous save can mean an indeterminate readback after
replacement. Before rejecting a staged CLI draft, permit one fresh,
read-only confirmation of the complete authoritative session. Require
every field, tab, lifetime, cursor and bookmark to agree. Never infer
success from partial salvage, unreadable data, or the presence of the
draft alone. Do not retry the write or replace a competing session.

Keep Finder opens in the update ordering until the update controller
actually starts, including when a failed Quit resumes startup. Count
a reference prefix against the work allowance as soon as it has been
copied, even if its subsequent parser projection fails.
