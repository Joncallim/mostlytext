# Protect drafts when another file change follows a failed save

## What this protects

A person who saves a draft under another name or moves it in Finder
must still be able to recover the draft, save again and close the
window. The app can finish writing a file before it finishes recording
which file to reopen. Another move during this gap can strand the only
way back to a draft. Finish the outstanding handoff while that window
still owns it. Keep the recovery link if the shared session cannot be
confirmed. The main risk is retiring a draft or allowing a different
window to publish an incomplete session. There is no change to file
replacement, overwrite consent, the recovery format or release policy.

## What failed

This amends the [editor recovery design](../redo-recovery-2026-12-24/README.md)
for [#17](https://github.com/Joncallim/mostlytext/issues/17) F01, F20
and F23, [#12](https://github.com/Joncallim/mostlytext/issues/12)
and [#8](https://github.com/Joncallim/mostlytext/issues/8).
Live main was `411216c05135fa01ac3517c6d3d6fe731b81de57`.
The combined editor branch at
`093681f7b6a664e18d10bf33b5a9bf26424bab84` includes the newer session
writer and Save As guard. The independent review of local tree
`6118d663` identified assumptions outside the original single-edit checks.

* The global session is the record of all windows. A native window's
  private tab store uses a deliberately empty writer. A successful
  local call cannot authorize removal of a recovery redirect. That
  redirect connects the saved document identity and recovery lifetime
  to the new draft until the global session includes the new name.
* Finishing a file write does not mean the new session was published.
  Retry must still find the source or its successor even if the user
  chooses Save As again. Reserving B forever after A → B → C can
  also prevent a later session update or close.
* Two windows awaiting only confirmation can each block the other's
  retry. A pending removal, a draft awaiting persistence and an
  unadopted replacement are different. They still need their owners.

### First run

`6d15efc1f9238fef2084c14d3167f814c1b9ddff` adds regressions only.
Select `WindowCoordinatorSaveAsPublicationTests` serially in the
[disposable app test host](../redo-recovery-2026-12-24/README.md#combined-application-checks)
on macOS 26.6.2, Debug. This uses real files, the regular model
factory and its global session writer with controlled store refusal.
Deliver the observed move explicitly to the same controller operation
that handles Finder moves. To check restart, copy only the durable
session to a new tab store with a fresh recovery reader on disk.

Six test functions ran. Both original controls passed. All four new
functions failed with 33 assertions across their cases in 5.099 s.
These are consequences of the failures below, not 33 distinct defects.

| Journey | Observed before the change |
|---|---|
| Refuse A → B, save B as C after writes return, with and without a later edit | C had the right bytes. B remained reserved and later edits could not publish or close. |
| Save X as Y in another window, with one or both session writes refused | Each Retry waited for the other window. Neither could close. |
| Move a dirty file A → B and inspect the session immediately | Even with writes allowed the session still named A. On refusal the link to B was gone. Both restores missed the draft. |
| Move B in Finder after a refused A → B | B remained reserved, the session was absent and Close stayed blocked. |

Archive SHA-256
`51dd1a34268cac3e3326c12bf4d7185c873853092faf05d8871dc6c4b9cc343b`.
First run log SHA-256
`e6eb2a9c36f61692a0d9a18db63efa23b1020bbbb2e6b99018f7a508d9dbc43b`.

## Ownership and sequence

1. Keep admission in `WorkspaceModel`. Before the next identity
   change, settle only a pending publication for this live destination.
   Match the document identity and recovery epoch, the identifier for
   this particular opening. Reuse the recovery retry steps to protect
   newer edits, publish, acknowledge the link and retire the source.
   Prevent concurrent replay. Keep work for unrelated or already
   retired sources separate. A failed attempt retains the notice and
   retry. Never clear a queue merely because a new path was chosen.
2. Keep multi-window publication in `WindowCoordinator`. An explicit
   destination publication may include a peer whose only remaining
   work is publication of its already adopted, live destination.
   Check that its actual tab participates and recheck before commit.
   Its own retry still owns cleanup. Preserve the barrier for general
   autosave, Quit, piped input, launch restoration and incomplete
   work. Every dirty peer must survive the normal recovery check.
3. Use `TabStore`'s verified rename publication from
   `ExternalFileController` before acknowledging a move. The window
   factory supplies the coordinator. Without a host use the verified
   local store. Confirm the published destination is still the
   intended one. A refusal leaves the redirect for restart. Keep
   sidebar and observed moves from taking the same lifetime away from
   unresolved Save As. Recheck operation identity across suspension.

All state transitions remain on the main actor. Existing file and
recovery operations retain their asynchronous owners. Check before
writing and after waiting. Keep an older attempt from consuming a
newer registration. No polling, new service or file format. Work is
bounded by open windows and outstanding recovery records. A failed
write must never trigger an unbounded retry. Continue to use the
existing local, accessible and translated Retry and Save As controls.
Preserve exact Unicode, line endings, selection, undo, file identity
and conflict state. No broader filesystem grants, new resources,
network access, export, update or signing changes.

## Verification and limits

Keep the failure above. Exercise refusal, successful readback, a
changed draft, overlapping actions, another pending cleanup, a closed
window and restart. Check bytes, epoch, reservation and close, including
the negative cases where a link must remain. Run targeted Workspace
tests and affected native app selections in Debug and optimized
Release. Review the changed boundaries independently, then verify
the integrated source and required hosted checks before merge.
A controller test cannot prove the end-to-end behavior of Finder
notifications, a physical crash or the final signed candidate.

## Follow-up after exercising a second file change

The session writer retries a changed snapshot once. In the first repair
the window could spend one attempt reporting its new title after the
snapshot had started. A real revision update from rebinding the file
could spend the other attempt. The trace saw a structural change first,
then a change in document generation from 4 to 5, before either store
call. Record the title synchronously before confirmation and retain
the real metadata update, the retry limit and the store readback check.
The test now also requires that the store actually saw the destination.

| Debug source | Result | Archive SHA-256 | Run log SHA-256 |
|---|---|---|---|
| `ba8488da` | 9 tests, 40 assertions failed in 8.730 s, including an absent owner and a second refusal | `c708fa76b19d7eef0754c34042c5cbee58d342ef2db654458d2d9f9b6a88f20e` | `8efd7eb09b58c8d95a84617c7e3e4cc2a39fe3a457b363e9aea681ed83b32c71` |
| `3917fa12` | 9 tests, 2 assertions failed in 19.313 s. A writable session still had the old URL and retained its redirect. | `880db3b2730ab93f1a2e3cb52e4a22b9ff725acf2b58162d3cd98af123b6d7fe` | `02b643b9dc25391992c73059752c26b10a22c99dad4a6bd027e2e6271c6088f8` |
| `b9e4bef1` | 38 tests in 8 suites passed in 28.273 s | `7244bd47fff550f07e044350a6e516f4a64dd78979b8c2ace077a3ea643eefa8` | `e987d7b9f5a82af321fdbf13d5716079c9ca8608c05fb0bf66fb17e6e35880a9` |

The tracing patch on `3917fa12` was confined to the disposable build.
Patch SHA-256 `5319d88a1af0a2e5ee70ea309bf99e1bd56a56d43518253a420fe94730ceca37`.
Log SHA-256 `8c86646e8f1cc2213d1c729433b6b7ed89fbd63bbf15098733d84caa354a848f`.
The package run of WorkspaceTests on this first repair passed 342
tests in 54 suites in 130.048 s. Log SHA-256
`7aafc2d7e7c294203ac3b12220a41511d40c1a106dd436309ede5515da5d82db`.

## Amendment before changing the first edit and sidebar paths

The next independent review found two more assumptions to test.
A person may type after the new file opens and restart before they
press Retry. Also, a folder drag can move a file before the app
discovers that the window still owes a session update. Both can leave
a draft disconnected from its file.

At `632c329b956e5f3382926a5ce313cd3e84166027`, run
`WindowCoordinatorSaveAsPublicationTests` and `SidebarMoveLifetimeTests`
in the same serial guest configuration. Fifteen functions ran. Nine
assertions failed in 13.399 s. Archive SHA-256
`c572a06c285dceda27f4f82145849f4b19fa92f30b7ff7a0650e59dd6dd9e9d6`.
Log SHA-256
`ee552f4cc2349381ce9acaa7ce4ccb93adefcc92fd717d2cab812bac10c86bf4`.

* A → B with B initially clean, an edit during publication and a clean
  Finder move each passed the direct check of B's exact draft. The
  fresh reader using the old session missed the edit in all three.
  A later Save or Retry is too late to establish reachability.
* A file and its containing folder both passed sidebar admission after
  the destination session had already failed. Reject both before the
  file operation. Keep unrelated paths available.
* The existing case-only and parent-folder moves failed URL and
  session checks. Repeat with generation and identity tracing on
  `dc75fbad`. Both saw a watcher result for the old binding between
  preparing and publishing the change. Availability for the case
  change and unavailability for the parent change advanced generation
  2 to 3. The draft, state, epoch and ID still matched. The migration
  had completed. The publication guard correctly rejected the stale
  version and restored the old path. The ordinary file rename passed.

Private tracing patch SHA-256
`e9f8b02d21f41cd8529cd14a60ba6b7e8289d0e6cf5ce59d22c79fbf95272cde`.
Log SHA-256
`0d0a276bda8ac4900bf6caf3483da0e48c131e5dd060df549f04d8d25de88a3a`.

### Revised boundaries

* FileCore owns the connection between recovery lifetimes. Associate a
  clean successor with its exact predecessor while publication is
  outstanding. Do not manufacture a draft for a clean file. On the first
  edit, use the existing durable write, readback, redirect and source
  retirement ordering. An old session must reach the new bytes even
  before another action. A failed redirect must still be retryable.
  Identical destination bytes alone cannot certify a failed link.
  Scope the association to this buffer and exact lifetimes. Never
  replace a different redirect or enable an older version to write.
  Keep same-path successors, failed source removal, verified
  acknowledgements and multi-step moves under test. Reuse existing
  disk formats and keep document text out of the association.
* Workspace and the app still own selection of the live document and
  publication. Prepare the connection before exposing a clean replacement.
  Clear the obligation only for the verified destination. Preserve
  current snapshot and window checks across all suspensions.
* Check the affected open paths in `SidebarMove` before disk changes.
  During the rename handoff defer notifications only for the involved
  bindings. Ask the monitor to read the current binding again on exit,
  including an abandoned operation. Never replay an old snapshot onto
  another identity. Keep substitutions, user edits, a new window and
  close protected by the existing checks. No wait on the main thread
  for disk I/O and no permanent suspension of observation.

Recheck the failed cases, the unrelated and refused paths, delayed
observations, a superseding edit and multiple moves. Repeat review and
the affected package and application suites on the integrated source.
This extends the scope within the same PR and the issues above.

## Rechecking the ownership decisions

### Observations in the private Debug host

The controlled interruption in `80d33688` delivered an observation
with the current request generation and the exact source URL during
the disk operation. The operation then threw. Four assertions in one
test failed in 3.734 s, including application of the temporary
missing-file result and failure to read the original source again.
Run SHA-256
`ee0192cf36247edc55a9f8e2868b8f85626bfc8f87fbc6c1b3a4c99510d25e0f`.

At `3dccfe8b` all 29 tests passed in 10.061 s across sidebar
lifetimes, admission, observed move retries and source fidelity.
Run SHA-256
`0a798b76fbd5a12390b7f03a1396a0124ab63845042099ff59f56647b2bd7169`.
The monitor remains bound. The controller defers observations for the
moving file's epoch and binding. Returning from the operation either
binds the successor, which has its own first read, or requests a
fresh check of the surviving URL. This also happens on error.

At `01722424` run `RecoveryBufferInterleavedLifetimesTests` in
the locked package, serially. Seven tests ran in 1.882 s. Six
assertions failed across consecutive clean moves and an interrupted
source removal. Direct access to the destination bytes was insufficient.
Run SHA-256
`314bcfedfa59afb902ba6712c32cc0d04630f11c0b5595b16327e5a94e8673e7`.

At `f201e2c5` the buffer remembers an unpublished path only on
its newly minted lifetime. There is no new on-disk state until
the first draft or verified publication. The first draft uses the
existing durable migration path. Both the dirty-session publisher
and the direct write now distinguish a thrown persistence failure
from a duplicate snapshot.

| Scope | Result | Run log SHA-256 |
|---|---|---|
| Package recovery, document persistence, moves, Save As and rename | 123 tests in 28 suites passed in 166.740 s | `4b99f7ed869c4f02cef3c686b00d94307e26b720c04ba10df599fa13e926a2a0` |
| App session, window publication, close, sidebar, observed moves, composition and recovery | 63 tests in 10 suites passed in 31.807 s | `1fb40c86e8e6cae143b6323b2edc8dd489e6eadf6def6986d0d34ba79e1cdf3c` |

### Further amendment for a reused name

Independent review found that a file using an old name can represent
two different things. Someone can create a new file at the old path.
They can also undo a rename of the same file. The app needs to
preserve each draft and distinguish those cases from a delayed write
to a destination that someone else now owns.

Use the package controls in `8cf48b319ebe2bf7c9171f02bec89cb1dedf5f90`.
All three cases reproduced. Nine functions, 11 failed assertions in
2.715 s. Run SHA-256
`59bd1b77416c8c025f5fc359863d5dae3fdb851b536dcc47b61af3bf1afdb017`.

* A new A2 could block the draft at B. An earlier session at A1 still
  needs a link to B. Allow that exact older lifetime to forward to B,
  without writing, claiming or retiring the new A2.
* A duplicate B1 with matching bytes could retire the only readable
  source after a new B2 superseded it. Recheck live ownership before
  accepting even a byte-for-byte match. Preserve the original and B2.
* Undo of a move can return to a saved name whose earlier owner still
  has a ledger entry. Limit reuse to a confirmed retirement or the
  exact saved predecessor in this chain. A different active draft
  cannot authorize reuse. Test both a refused and a verified first move.

Keep the decisions inside FileCore's existing recovery and publication
operations. These are controlled interleavings. The tests do not
claim that Finder or the app normally opens the same file twice.

### A second launch changes the evidence for ownership

The Debug tests at 7b4eb8e0 reported 15 failures on reused names and
four editor failures. Both groups passed in the 50 focused tests at
7e884af1 (77.321 seconds). Independent review then identified two
assumptions that only hold while the app stays open.

At ade7fc02 a fresh reader recovered the moved text, but put it in a
tab for a different file that had taken the original name. Publication
of the next edit failed and a second restart lost that edit. Also, the
return to A failed in three cases after relaunch. The ledger still
knew which saved document owned A, but the new process had no memory
of removing its recovery copy. The 12 Debug tests took 4.500 seconds
and reported 15 failed assertions. The marked Backspace controls for
external replacement and paired punctuation passed in this run.

* Keep the exact source and destination lifetime checks. A restored
  predecessor must be live, agree with every current owner, have no
  outstanding write and have no draft on disk. A failed lookup cannot
  prove absence. Only use this rule at confirmation or when returning
  along that same chain of moves.
* When a verified redirect leads to another path and someone else owns
  the original name, restore the draft as a separate unsaved tab. It
  gets its own ID and epoch. Preserve its position and encoding. Do
  not carry over a path or a base hash that would authorize a save to
  the other file. Read the complete session before publishing anything.
* Recheck the redirected bytes and owner before committing the new
  recovery. Keep the old session's redirect readable until a replacement
  session is verified. Use the existing session format and ledger.
  Leave both files and the other owner's recovery untouched.

Debug archive SHA-256 at ade7fc02
`749c1e14ef8f5222b8a0e3e1705914dc5bad67970b6d4a7283b7c1ce77221a01`.
First log SHA-256
`09c230f02abab2bb1cb023cc8bad5699c0c08807473e1c09834263ce25f26e65`.

### Bound the number of copies when session saves keep failing

The first package compile exposed inaccessible fields on the new
cross-module draft record. Package visibility corrected the build.
At 651ab9f5 the 41 focused Debug tests in five suites passed in
11.138 s. The recovery cases included both new restart failures.

Review then identified a repeatable storage cost when publication
stays blocked. Keep the following two failures separate.

* The first repetition at 1c16ccdd let the test window write to the
  canonical session on its delayed save, even after the coordinator
  refused publication. Both cases failed before proving the copy count
  (17.543 seconds). The app uses separate stores for these owners.
* At 4c968ca3 only the coordinator could publish to the shared file.
  The immediate case passed. With publication refused twice the
  second restart restored the right text, but issued a different
  untitled ID and left four recovery files where the first restart
  had left three. Two assertions failed in 1.145 seconds.

Reuse the existing detached draft on a cold retry only. Give a newly
detached tab its own fresh managed recovery epoch as its untitled ID.
Require the exact direct redirect from the old session, that same
managed ID and epoch, readable bytes and confirmed current ownership.
Never reuse an already active lifetime, infer an owner from the file
name or clean up another document's draft. No new ledger field or
directory scan is needed. Preserve the last edit across two refused
publications, a successful publication and the following restart.

| Debug log | SHA-256 |
|---|---|
| 41 focused tests | `517966e23201bd5c8db8699da003a0f7f1eb65390dd0dd43504512fe59c49892` |
| Earlier test window published | `fbcd48cd3ff8470eb91c6e67a9802db226e19a8f97e7ffeb949551f12663b9d9` |
| Separate stores, extra draft | `730c97033ef3ed2f8db64b019e93573ba567a2bd17163506ba1d647c1f3822b7` |

## Close, Quit and sidebar moves during an unfinished save

A file on disk can be clean while the window still owns a recovery
retry. Losing that window can leave a stale session. The integrated
review of `970a7608` (main `c172ccc3`, editor stack `69b4af64`)
identified three ways to lose or move that owner. The contract for
#12, #17 and #8 is to retain the owner without a new store, background
wait or permission.

* Reuse the workspace's active save, destination reservation and
  recovery records. Check them when requesting Close and when applying
  an asynchronous sheet choice. Revalidate the original tab and the
  retired lifetime, including intervening edits and marked text. A
  retained editor still needs a writable recovery lifetime. A clean
  destination alone cannot release a publishing window.
* Quit owns the last snapshot decision. Refuse an unsettled save there
  without preventing the saving document from publishing its own
  session. Keep Retry and a later normal Close or Quit available.
* A sidebar operation must cover the entry reached through a different
  parent spelling. Compare actual parent and ancestor identities as
  well as the entry, without following a moved final link or treating
  a second hard link as the same entry. Preserve existing path spelling
  and guard the interval before mutation. An uncertain move can be
  refused before disk changes. Do not expand access or infer a new
  bookmark.

First exercise the production sheet continuation, held and refused
publication, failure arriving after a Quit snapshot and a pending
destination under a linked parent. Use deterministic barriers and
positive controls for normal retirement, successful retry and
unrelated moves. Keep the first failures, then run the affected
workspace and mounted app suites in Debug and Release and re-review
the boundaries. Neither these checks nor the previous signed alpha
establish acceptance of the final installed candidate.

### Before adopting the new file

An independent recheck of `e402deee` found a second interval. Between
the disk write and adoption, the old tab can still be untitled. A
recovery retry can also refer to a destination the window has yet to
adopt. The owner of that path is the existing Save As handoff or
recovery record. Check these names at sidebar preparation and again
immediately before disk work, using the same parent and entry rules.
Keep unrelated operations available. Hold the real destination before
adoption, try both a file move and a move of its parent through a
different spelling, and verify the resulting session and disk bytes.
Keep a move that was prepared before the save as a separate control.

The held write at `b037a408` exposed the missing owner for all four
move orders. During the disk operation hold the reciprocal exclusion
in the same document handoff owner. A later Save As into the moving
entry should receive the existing retryable write failure before
accepting a baseline. Release the reservation on every exit. Never
wait on the main thread or follow a final symlink to decide that an
independent entry moved. A newer session retry also reserves its
destination even after the writer has finished.

### What the saved files and the next session showed

On 26 December 2026 we stopped the real operation at each handoff.
These tests use disposable files in an isolated macOS guest. The app
selection runs the production methods with the private native test
host. The Close case calls the same continuation used after the user
chooses Save. It does not automate a click on the sheet.

* At `513eeab2`, four of six tests failed with 16 assertions. A refused
  session write and a second Close during publication both lost the
  window needed to retry. Quit reported success before a held cleanup
  failed. A linked parent also let a move bypass the pending destination
  check in each of the four file/folder and path spelling combinations.
  The failures demonstrate loss of the recovery owner or a stale name.
  They do not establish that the editor destroyed the original text.
* At `819edeb7`, the same cases and surrounding close, recovery and
  move controls passed. The independent file and session review of
  `e402deee` then asked about the gap **before** adoption. At
  `b037a408`, the existing controls passed but the new test failed
  in all four orders. A sidebar move relocated the new file while
  the untitled window could still adopt its old destination.
* At `c4f50630` the destination and move claims exclude each other.
  The checks cover both orderings, a failed move followed by a write,
  a prepared move, a pending recovery retry, reopening and exact bytes.
  The second independent review found all four concerns addressed
  and requested an explicit check of the stored file and recovery
  epoch. `9a4b0119` added it to each pre-adoption case. These were
  source and log reviews. The reviewers did not operate the guest.

| Revision | Private run | Result | Log SHA-256 |
|---|---|---|---|
| `513eeab2` | Debug app | 2/6, 16 issues | `8276467adcb5c77579a32f1f533c86cd653b2f7345ebbe3e471b37dbc8c61993` |
| `819edeb7` | Debug app | 47/47 | `14a0579861d53fca8a58d242f294ecb616c1307eef87da20bb313d2347334cf4` |
| `e402deee` | Debug workspace | 40/40 | `acee74c9194c36530ef463cd7be714b3f39e31701c9c5e8d8ebc349892733f48` |
| `b037a408` | Debug app | 2/3, 12 issues | `10a7efc1471081cb7b7fdfedcf9ecb86eaac50e90fa018b4868c5743fb292489` |
| `c4f50630` | Debug app | 61/61 | `3daa49977c87ee7bb6bbc2f94809fb9905d2f63cf6ad75bbdb76a38847cb33eb` |
| `17ec21dd` | Debug app including Outline | 62/62 | `1c2ace7cbf5ecb4fa4339322b3415a88f4acea7106cb5024d1979340bc397bf4` |
| `17ec21dd` | Debug Workspace | 344/344 | `2b68b3961abe5ef48587fadde1b91738aae07b76114739b0ef944b6ba125c386` |
| `17ec21dd` | Release app | 61/61 | `31658b9da0c8e8d50f4aeb83ef9040f7670ba4db4893c7e72020f60bae4a509a` |

### Protect the last session while a sidebar move finishes

The post-fix review of `6f2367b8` identified one more boundary for
#12 and #17. A successful disk rename is followed by an asynchronous
tree refresh. The window may still show the old file or folder name
until the operation returns. A final Quit snapshot in this gap can
name a missing clean file or drop a folder bookmark, even though
the file bytes survived. A registered move has an existing lifetime
in the coordinator. Use it to refuse a final Quit snapshot while that
move is active, including a move begun during recovery work. There is
no need to wait on a task that may itself be publishing a session.
Distinguish a refused session from a failed recovery write. Keep
the rename's own publication, ordinary Close and separate documents
available. No new bookmarks, dialogs, storage or access policy.

Exercise a real disk move and ask for Quit before acknowledging the
operation. Read back any incorrectly accepted session in a new tab
store. Check both a clean file and a folder-only association, plus a
failed operation and a move starting during the last snapshot. The
next Quit must be able to publish and reopen the settled path.

### What happened on Quit

At `7f254749` the four-test selection failed with nine assertions
in two tests. In the first case the writer reported success, but a
new tab store did not reopen the clean file that had just moved.
In a second case the open file was outside the moved folder. It
reopened without its folder bookmark. In the third ordering a move
registered during the recovery wait still let Quit publish. The
underlying files kept their original bytes. The saved name and
folder association were the problem.

At `979fcfa0` the coordinator checks its existing move registry at
entry and again at the final commit. It returns the existing session
publication failure, leaving the app open for a retry. Only termination
needs to wait for a coordinator-wide move. The command makes no
assumptions about which window uses a folder. The window publishing
the new name and ordinary saves still work. An operation that throws
releases the claim. The tests reopen the successful replacement
session in a new tab store and compare the exact destination bytes,
the restored name and the folder's physical identity.

| Protected Debug run | Result | Log SHA-256 |
|---|---|---|
| First close and move cases at `7f254749` | 2/4 in 3.641 s | `30cfc5cc152709b7eef4b2c9d48f79bf4f4e60406883f8d31ec88c41521318e2` |
| Including the save, retry and CLI controls at `979fcfa0` | 63/63 in 53.404 s | `565f41c961aad38576dc38aa22bd34e3c59891d5a60c0cd9a5272e3b45333e7b` |

These checks exercise the real termination writer at a controlled
point in a real file move. The test host stays alive to inspect the
session. A manual Quit confirmation and a fresh launch of the signed
candidate remain separate checks.

The cases are `quitDuringRefreshCannotForgetTheMovedDocumentOrFolder`
and `quitRechecksTheMoveAtCommitAndAllowsRetryAfterFailure`. They use
a fresh tab store on the same in-memory session provider. The failing
build has the assertions one line earlier than the committed listing.
The independent review compared the names, expressions and order of
events. It also checked that both guards cover the coordinator's
registered moves and that errors release the claim. It found no
remaining critical or high-severity defect in that scope.

Both Debug builds share a launcher. Their different loaded code
identifies what ran.

| Build | Test archive SHA-256 | Loaded Debug library SHA-256 |
|---|---|---|
| Before | `fa624d50ef51fe1203e2eb2b672007ce7b7df30f5efd614f46f8f37db98b45ab` | `b7725ff2c68fc49e9f97365806fedfb60e4c93bc3d1cbbedaec8c086360a2ade` |
| After | `4b4562d55647a068446f1b283a75dc4e3b7eac4d3b23264b2ad4a37581b8f60a` | `1ac454d70c4c9d2ff725368db90f409d5ad8a35f4f4c0a49ae654c5a79ca62f7` |

See [Undo across Save](save-undo.md) and
[Quit during a Finder move](finder-quit.md) for the later
keyboard and recovery checks. The [combined test record](verification.md)
includes the first failure while piping a draft into the app,
the timing controls and the checks on both saved sessions.
