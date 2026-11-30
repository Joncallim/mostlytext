# Keep sidebar actions with the state that produced them

A collapsed or unavailable folder must not leave a hidden child armed for
Rename or Duplicate. A closed window must release its watchers. Reopening a
folder at the same path must not let a callback from the retired watcher
change the new view.

On baseline `43145780`, preference changes and successful reloads reconcile
row state, but other paths publish new rows independently of that step. A
closed window can also start its already-queued refresh, and a move can keep
refreshing old-root directories after a root replacement.

Use the row index already built by FileTree to clear a selection, rename
editor or pending open when the row disappears. Reject a Folder command if its
selection does not name a displayed row. Keep a registration identifier with
each watcher and check it at delivery. Retain the existing subtree cache and
expansion policy. Refuse late refreshes at both the closed window and disposed
FileTreeModel. Use the move's existing root context for each follow-up read.

Exercise collapse/reopen, root failure, current and retired watch delivery,
disposal followed by queued refresh, and a root switch between move refreshes
using controlled reads and disposable files. Verify that deliberate operations
still work while the root and window are current.

The JSON Outline also keeps rows visible while a newer, debounced analysis is
pending. A row's UTF-16 range only applies to the text that produced the row.
Clear a queued jump when a new result replaces that text. At consumption,
compare the analyzed bytes with the live editor text and discard stale
navigation. Matching rows remain selectable immediately. The existing analysis,
collapse state, button visibility and source text remain independent of this
one-shot check.

The mounted-editor-independent JSON probe used the production analysis and
outline modules. After a space was inserted before a value, an old row
selected ` 12` in the changed buffer while the fresh range selected `123`.
The fixed package cases cover both an edit while results are held and a new
publication arriving before consumption. The old jump is cleared in both
cases.

The two initial FileTree model regressions failed on baseline. A hidden
selection and both row intents survived collapse and reopen. A disposed
model reopened one watch in the delayed refresh. In the corrected branch,
the locked Release FileTree and OutlineUI selection passed 163 tests across
18 suites. Independent reviews confirmed the callback and range boundaries.
The first review also added controls against restoring retired rows during
preference rebuild and using hidden selections to reveal in Finder.
