# When the document changes during an action

An edit made while Save As is finishing belongs to the destination once
the save succeeds. An outside writer still owns a new or replaced file.
A pending reload takes precedence over an old Undo action. A line command
must preserve the line break even when removing one space would turn two
line endings into one. These are the boundaries checked here on 23 December
2026. [Earlier checks of the document panel and editor](README.md) remain
separate.

The [caret, replacement width and line-number checks](reflow.md) cover
the later combined build. They include the original hosted failure,
the first local failures, controlled regressions and the relaunch finding.

## Controls and results

| Action | First failure or control | Correction and verification |
|---|---|---|
| Choose a Save As destination, then create or replace it while the reservation is pending | [The first read accepted both competing writes](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-7994102961). | `72f422e9` → `c24d7afc`. Capture the selection before resuming the panel caller. Check the name, resolved path, parent and file identity around the detached content read and at publication. Both writers kept their bytes. |
| Type during successive Save As recovery writes, interrupt cleanup and keep typing | A later Save wrote to the source. On retry, a dirty snapshot could be called clean or left behind. | `814cded3` → `d85f040d`. Adopt the last durable revision of the same tab before yielding again. Repeat with the destination already written and a later edit during retry. Check both files, the active tab, the next Save and a fresh store. |
| Save over the original path, interrupt the session write and relaunch | An old session found disk text instead of the later draft. A clean handoff also lost the first edit that followed it. | `89fd2cd7` → `d27ced6d`, `8106fb57` → `1c9b0a46`. Publish ownership and a redirect between distinct recovery epochs together. Follow the chain from the frozen session to the verified owner. Exercise restoration, subsequent edits, interrupted acknowledgement and cleanup. |
| Return to the saved text after an intervening draft | Reverting while ownership or removal failed could restore discarded text. After the first repair, two ownership failures with a second edit still left cleanup comparing the wrong draft. | `17fc649a` → `d2d7cac6`, `227f1e7b` → `a62b59bb`. Check exact staged bytes, pending request and version on retry. A canonically equivalent spelling cannot claim the staged file. The preceding session remains readable until ownership commits. A delayed older write is refused. |
| Outdent, remove markup or move a line at a mixed line ending | [Both the menu and Shift-Tab removed a line](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-7993873743). A moved selection could have negative length. Combining marks displaced endpoints. | `0e95aeff` → `11dd3099`, `814cded3` → `d85f040d`. Decline only a destructive join. Preserve complete CRLF, scalar spelling and terminal lines. Check the new selection by typing over it and undoing both operations. |
| Open a folder match, change the root while focus or layout waits | A queued reveal could act after the destination chose another folder. A stale snippet could run under a different syntax. | `a5853c55`, `a10d74dd` → `b9bade59`. Require the original navigation and the destination’s current request and association through focus and layout. Recheck document, lifetime and syntax before a snippet reads the clipboard. Test the valid and cancelled paths. |
| Replace an ordinary export target during resource authorization | [The outside writer lost](https://github.com/Joncallim/mostlytext/issues/11#issuecomment-7994715012). | [Six create and replace cases](https://github.com/Joncallim/mostlytext/issues/11#issuecomment-7995972973) cover standalone HTML, self-contained HTML and PDF. Carry the original approval through rendering. Retain the source and discard stale publication. |
| Cancel input after a parse or a locale change | [Equation and heading actions disappeared](https://github.com/Joncallim/mostlytext/issues/9#issuecomment-7995694808). The first locale control still showed fallback content. | `a10d74dd` → `9782994a`. Reconsider the current parse on composition settlement. Keep existing document and action identity checks. [Both controls passed](https://github.com/Joncallim/mostlytext/issues/9#issuecomment-7997118408). |
| Change a saved HTML page’s folder permission after typing | [The page went blank](https://github.com/Joncallim/mostlytext/issues/13#issuecomment-7995712788). The 96 × 100 proposal needed 250 × 222 for HTML and 96 × 192 for Markdown. The next check found an unreadable explanation at minimum height. | `9782994a` keeps a compact mode control, explicit folder permission action and a scrollable localized explanation. Test that the old page retires, unsaved markup stays out of WebKit and Source remains available. |

## Failures that shaped Undo

The [first attempts](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-7996836468)
remain failures. Cancelling an insertion used to consume an Undo step and
discard Redo. When a temporary history was introduced, replacing the model
during commit left history addressing the previous text. A longer replacement
lost characters. A one-character replacement terminated the test host.
The report records SIGABRT and the log records a range exception. The
complete chain of exceptions is unknown.

Independent review then proposed replacing the binding just before replay.
Commit `你好` at offset 5 of `hello world`, publish `z` without rendering,
then invoke Undo. The first mounted control requested range `{5, 0}` in
length 1. Its stack resolves to the marked inverse at
`EditorTextView+Composition.swift:104`, inside the Undo at
`EditorCompositionStateTests.swift:156` in that snapshot. Checking for the
replacement inside the callback still failed with an unmatched Undo group.
The two reports record SIGSEGV. These are specific failures in the proposed
editor change. They do not explain the old parser read in #19.

The corrected tab history checks the binding before replay. If replacement
arrives inside an action, it removes obsolete history when AppKit finishes
the group. Committing inserts one real action. Cancelling at a single
insertion point discards only the temporary history. Selected-text replacement
keeps its own deletion semantics. Recheck ordinary and marked input, both
directions of replay, the binding, the line index, the next edit and Undo,
and release of the closed view and its owner.

The first lifetime assertion allowed 150 ms. The unchanged window control
also remained alive at that point. All three later observations released
the view, owner and history in about half a second. A discarded weak delegate
left the index stale in an early fixture. A separate run saw a still-open
event group. A diagnostic run recorded all 16 typing and replay boundaries.
The final checks continue to require a closed group and byte equality.

## What the numbers cover

* The first mixed-command and Save As selection reported 47 failed
  expectations in 30 tests. The initial retry repair refused valid moves
  and left an interrupted retry blocked. The corrected Release selection
  passed 258 tests in 29 suites. Additional focused checks found the
  same-path failures above, including 16 failed expectations after
  reverting and seven after repeated ownership failure.
* A parallel 89-test run recorded 11 failures while the conflict test’s
  short entry barrier elapsed alongside the lifetime stress test. The
  serial 89-test run passed. The later serial passes covered 117, 121
  and 138 tests. The final 138-test selection also passed the repeated
  interruption control. These are overlapping runs. Earlier setup errors
  included a missing fixture directory, an early ledger hook, incorrect
  Swift call labels, a source change during compilation and an incorrect
  layout measurement API. None is counted as a product pass.
* At `6810350d293526b3c5759be084646ef25c51397e`, a locked, optimized,
  serial package selection passed 220 tests in 27 suites. A separate
  foreground Debug host in a disposable macOS 26 guest passed 230 tests
  in 29 suites. The 75-test editor, Preview, navigation and export subset
  passed twice more on the same payload. The host uses the real editor
  and windows with a test entry point. It does not measure production speed.
* The first optimized guest package run found 14 binding assertions in
  two tests out of 98. The manually assigned delegate did not install
  the production Undo and Redo observers. The storage changed but the
  binding kept its old value. The existing full-view publication tests
  passed on that same run. Both new cases now mount through the application’s
  `EditorView`, retaining every binding, index and history assertion.

  A rebuild including the full-view fixture at `361bd1ca` passed **98
  tests in 15 suites three times** in the guest. The SHA-256 of the
  optimized package test executable was
  `2664755de18e6bf5ad0855453813fef25ca573b851d6a357c00878b88073b85e`.
  The original failed executable and its log are identified separately.


The final Debug guest host on the same source passed 230 tests in 29
suites. Both the package and app builds recorded the change from
`6810350d` to `361bd1caeeba300c667e6bc4d076f19958699632`. Only
`EditorCompositionModelReplacementTests.swift` and
`EditorCompositionStateTests.swift` differ. The SHA-256 of
`git diff 6810350d 361bd1ca` was
`90d096718aff38f6da89bc11b91f1ceb4b4b56af89918b6b84745fd2ff52dbbe`.
The Debug archive was
`f60863e4e7767d70f457462ec0c6e42cf87960628764d20a2408210fae6afb39`.
The guest host built the selected Swift Testing sources into the app
module and substituted a test entry point. Its tests include
`MathPreviewLiveSourceTests`, `SecuredHTMLPreviewNativeTests`,
`FolderSearchNavigationTests`, `OrdinaryExportSnapshotTests`,
`SnippetPickerTests` and workspace indexing. The optimized package run
included `EditorComposition`, `EditorTabUndoIsolationTests`,
`EditorUndoPublicationTests`, `EditorLineIndexWiringTests` and
`EditorMoveLinesMixedEndingsTests`. The normal hosted Xcode jobs are
separate checks.

## What happened in the ordinary app

These checks used a French, locked Release build in the same disposable
guest. It launched through the normal app entry point. To reproduce
the source, start at `6810350d293526b3c5759be084646ef25c51397e`,
merge `eb7d8da46ae6f1d61b8af14305b1763e2deb24c6` from #483, then
`aebe1c18d821ca5b933edd04cb474293ac59d6eb` from #487. An independent
reconstruction produced the same Git tree. The later #487 evidence
commit did not change the app.

| Item | Identity |
|---|---|
| Combined Git tree | `11f2e379aeed89993f6845c49accf88992e69cbe` |
| Combined MacDown2 tree | `986b39503e0372e586f5f620c785b5f57f0db7f8` |
| Release archive SHA-256 | `a1ad16678348369d4b75186bac2ad59e99533b3ce30eb535620167753b3ebaae` |
| App executable SHA-256 | `ea34c5693b6fa715d66a45076ac23250a6bf963e06730e0eadc356ce51a1f8ef` |
| Private capture index SHA-256 | `1d9e55b645bc59ae1c3b61a05b975660026ff65cab1c528b72a17d64cedd5710` |

1. Put the caret on the second line of `a\r \nb`. Both Decrease Indent
   and Shift-Tab preserved all five bytes. Repeat with `a\r    z\nb`.
   Outdent gave `a\rz\nb`. Save, Undo and Save restored the initial
   digest. In `one\rdeux\r\nthree\nlast`, select the first line including
   its terminator, move it down and type `x`. The result was
   `deux\rxthree\nlast`. Two Undos returned the original bytes. The
   window still asked about saving. Saving preserved those bytes.
2. Open `Copie.md` containing `original\n`, append `VersionB`, then
   use Save As and confirm replacement of the original. Append `live`.
   The file contained 17 bytes and recovery held 21. A full quit and
   relaunch reopened the same tab and epoch with the 21-byte text and
   caret at 21. Save wrote the 21 bytes and retired that draft. Disk
   SHA-256 was
   `04889afbe6de9d67ab3cf22b8b486fa941d25cc283123d5f538beb28f3766970`.
   Two copy attempts after Control-Shift-Tab left the previous clipboard
   unchanged. A focus ring was visible during keyboard navigation.
   Clicking the editor and switching windows normally both allowed an
   exact copy. This check makes no claim about keyboard focus traversal.
3. Add `K` after `Z` in the 126-byte `Plan.html`. Two early drags
   missed the divider. Drag from the divider to minimum width, then
   shrink the window. Authorize only the containing folder. The complete
   French explanation and the Source and Rendu choices were accessible.
   Source copied all 127 bytes. Rendu withheld the unsaved document.
   Save showed `ZK`. Undo and Save restored SHA-256
   `f8edaa08b6cc1b6610fac91c6b9766068228088195cbec462c9265cd5622a6e6`.
4. Open two separate `page.html` files, each with a comment containing
   `<head>` before the real head, identically named local PNG and CSS
   files, a fragment link and two loopback URLs. The green page withheld
   its image and style until the green folder was approved. The link
   reached “Fin green”. The blue page did not inherit the grant.
   Returning to the green tab and moving to the top showed its resources.
   Closing and reopening it withheld them again. All six fixture hashes
   matched. The guest HTTP listener recorded the deliberate start and
   end controls only. This checks the two URLs on each page. It does
   not measure all network traffic.

## Scope and remaining checks

The locked app and standalone CLI built successfully. Both compliance
checks passed with zero unverified entries. Strict lint and the formatter
passed. The combined build accounted for 838 compiled sources, 16 catalogs
and 746 distinct keys, with no missing routes. The branch scan covered
61 plain-text uses with no exceptions and left four items for manual
review. Static independent reviews examined file identity and recovery,
editor and Undo ownership, navigation, Preview and export. Their
counterexamples informed the regressions above.

[Digests of the local records](ownership.sha256) distinguish initial
failures from corrected runs. Labels identify private evidence. Raw
reports, captures and local paths are excluded from this repository.
These checks establish specific behavior in a development build. They
leave final-head CI, the integrated release review, the signed candidate,
manual input-method coverage and release approval separate. They make
no new timing claim and do not resolve the historical parser trigger.
