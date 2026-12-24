# Retry the operation that actually failed

This extends the save and recovery work in [#491](https://github.com/Joncallim/mostlytext/pull/491)
for [#17](https://github.com/Joncallim/mostlytext/issues/17) F01, F10, F15 and F22.
It retains the [save feedback](../../../issue-57-findings.md#symptom-2a--save-has-no-progress-or-failure-feedback)
and the [destination checks](ownership.md). Main at review was
`411216c05135fa01ac3517c6d3d6fe731b81de57`. The working branch already
had the destination, session and draft changes at `e584289b`.

## What the user needs

* Editing A and choosing Save As B does not authorize a write to A. If
  the initial choice goes stale or the write fails, Retry must ask for
  a fresh destination in the same window. Cancellation writes nothing.
  A different file at B must survive. Preserve the latest edits.
* If a user chose a file encoding, a retry keeps the same encoding and
  byte order mark. An ordinary save keeps its normal behavior. An
  unrepresentable character still stops the write and names the
  attempted encoding.
* A cleanup error may offer Reveal only for an actual recovery location.
  A document ID can be a UUID or a serialized URL. Neither is a path.
  Keep cleanup pending across repeated failures. Preserve the current
  error when an earlier operation finishes late.

## Ownership and failure modes

Workspace already owns the failed save, document lifetime and recovery
action. Keep the attempted command with that failure. The value must
carry no document text, destination authorization or retained window.
A new error, dismissal or different document invalidates the old action.
Dispatch on the main actor through the coordinator's explicit window
commands, which already handle close, panel admission and writer checks.
Continue to use the existing revision checks on disk. Do not retry an
old destination or let the current key window choose the file.

Pass precise recovery errors through the retry path. A session or draft
failure without an artifact needs a neutral message and no Finder action.
Use localized native controls, preserve the existing accessibility
identifiers and leave keyboard actions available. No changes to file
formats, privacy grants, persistence, exports, dependencies or update
behavior. Retain only fixed-size intent and the existing document
identity. No content scan on the UI path.

## Verification

Start with temporary files, a fake save panel, a destination that appears
after the panel decision, injected write failures, exact byte comparisons
and repeated cleanup refusal. Cover cancellation, dismissal, overlapping
failures, a different document lifetime and a second open window. Check
the existing save, conflict, cleanup and session tests with the locked
package, then the app tests, lint, catalogs and hosted checks. In the
protected app, repeat with two windows, a real sheet and Finder. Check
the visible file, byte order mark, title, document state, error text,
focus and retained drafts before and after Retry, cancellation and close.

## Recovery notices in narrow windows

The first mounted failure at `0dc2c852` showed a fourth risk here.
For the Polish recovery notice with a 64-character stem, the lower Save
As edge was 11 points outside the visible area at width 228 and 27 points
outside at width 186. Retry retained the correct target and encoding in
the separate two-window test. Scrolling away from the message to find an
action is still a poor recovery path.

Keep the existing file-notice layout, 166-point outer limit, natural
button widths and identifiers. Share the external recovery explanation's
46-point vertical scroller with workspace warnings. Short text should
keep its natural height. Longer text must remain available to scrolling
and accessibility, including the whole filename. No new translated
copy, competing layout owner or menu command is needed. Exercise both
kinds of recovery, the competing file and an already-open destination
at narrow and wide sizes. Keep the existing visibility assertions.

## Reproduction and repair on 24 December 2026 UTC

The [before cases](https://github.com/Joncallim/mostlytext/commit/ba4a8fa4cca1f1c7a2ed65b4265d0aef496c1a66)
used the same call the original Retry button made, `await model.save()`.
The first run reported 13 failures across three methods. The Save As
case covered both a destination that appeared after selection and an
injected writer failure. Retry wrote the edit into A instead of asking
for another destination. Two checks also found that an explicit UTF-16
little-endian save fell back to UTF-8 on Retry. A repeated draft cleanup
failure produced a file path beginning with `file%3A` from a serialized ID.

The [repair](https://github.com/Joncallim/mostlytext/commit/220c1e23e21033c8fada32039ad266a155459e7b)
binds an action to one error, one tab lifetime and the active tab revision.
Retry rechecks them after waiting for pending recovery work. A failed
Save As gets a new sheet, and a failed save with an explicit encoding
rechecks the current text against that encoding. A missing backing file
can route an ordinary save to a new sheet. An explicit encoding retry
cannot silently change to another operation. A conflict disables an
in-place retry. The editor keeps the available recovery and conflict
actions. A failed removal can identify a recovery document. Session
errors, failed writes and retirement markers do not supply a Finder
target. The original revision protects a newer notification across a
batch of cleanup retries.

From the package directory on arm64 macOS, use the checked-in dependency
lock. Run the first command at both revisions. Run the second at the fix
in an isolated test account.

```sh
swift test --force-resolved-versions -c debug --no-parallel --disable-xctest --filter SaveFailureRetryTests
swift test --force-resolved-versions -c debug --no-parallel --disable-xctest --filter WorkspaceTests
```

The first save and cleanup repairs passed the original three methods.
Independent review found additional cases where a stale action or an
internal marker could still appear. The expanded run had seven failures
in four methods. With the safeguards, all 11 methods passed, then 19
with the recovery race and surrounding coverage. A second reviewer check
found no remaining blocker on those paths.

The first protected package run failed loading Testing.framework before
running a test. Setting the framework path inside the sandbox let the
same SwiftPM helper load the suite. The earlier package passed 339 tests.
The repaired package passed 342 across 54 suites, including the rotated
draft race with and without an intervening message. These runs reused
the built Swift Testing bundle, a separate home and sandbox denial of
personal document and app data. No app was opened in the owner session.
The source diffs used in the original failing run and final package run
match the committed package changes respectively. Local first failure
log digests are retained for comparison.

| Run | SHA-256 |
|---|---|
| Original three methods | `c45cb0aeb0a659327309b0e22598386610c33d31fb23051207f9a422c509c2b3` |
| Expanded checks before the additional safeguards | `53bff2a7536d080d2f93e9b792cfc6634f5cb113d6e9d25d7b16dfce4065748f` |

## Recovery and the Save As sheet in a real window

On macOS 26.6.2 (25G83, arm64), the [first layout run](https://github.com/Joncallim/mostlytext/commit/8db7477e92435c5080e1de43c18bc5c0f4829cbb)
put the Polish Save As action 11 and 27 points beyond the visible edge
at widths of 228 and 186 points. The two-window encoding test passed in
that selection. [The correction](https://github.com/Joncallim/mostlytext/commit/2a9b9d80811597027f35f6c0aeb85ba44a781cf8)
shares the external file notice's short-text and 46-point scrollable
layout with workspace errors. It keeps the complete message available to
accessibility. An independent review found no further blocker there.

[4137b5fd](https://github.com/Joncallim/mostlytext/commit/4137b5fdff47257885173e410ce15f6ee1ab1253)
passed the following Release checks in a disposable Mac. This test app
compiled a selection of app tests alongside the product sources. Its
executable SHA-256 was
`059d975d4dc85b037b5d1756f5ab33e84d78f49d5f093778da6e370e81f3af5f`.
The [ordinary installation](../migration-window-2026-12-23/managed-themes.md)
was a separate build. Neither qualifies a signed release.

* All 15 PseudoLocalizationLayoutTests methods passed. The 273 banner
  observations cover 39 action cases at widths of 1100, 700, 567, 400,
  228 and 186 points and a return to 700. These check the exposed
  controls and text bounds. Actual VoiceOver speech and language
  approval remain separate.
* The 67 file, document, window and recovery tests across 15 suites
  passed, including explicit byte order mark retry in the originating
  window. A later file comparison found a test storage leak. The
  isolation result below supersedes that aspect of this run.
* A local interactive control used a real NSSavePanel. With A dirty and
  the attempted destination B now owned by another writer, press Retry,
  cancel, then retry to C. Both sheets attached to A. Cancellation left
  A dirty and C absent. On success, C held the 19 UTF-8 bytes of
  `newer\r\ncafé ✏️`. The window became clean, named C, and the old
  retry expired. A, B and the other window's file retained their bytes.
  The other window kept its unsaved text, edited indicator and no sheet.

The first interactive control timed out waiting for an already dismissed
sheet. The separate byte check succeeded. The next run rejected two
spellings of the chosen URL under /var and /private/var. Keep both
failed results. The final control waited for the sheet on the initiating
window, then verified the model's destination and the chosen regular
file by device and inode, as well as all the file and window assertions.
The local control is supplementary to the committed regressions.

| Local log | SHA-256 |
|---|---|
| Initial mounted actions | `9c03bd0304c6efb7af6e1eb3a34b5d23ec2dd199eee230268a424e4db438d069` |
| Initial interactive timeout | `606215ccf6496363d28c812aa20d3d3c79b92b4da0780e28576ba8d3fb196ab0` |
| Second interactive failure | `13294e07b74a653e60fff37ef7bd875fad7f349006de7811f1ce951725ee55dd` |
| Passing layout selection | `e8265b5cf72e43674fbecf5fed136980b629cdd348e42fff8f23cb38994b419b` |
| Passing file and window selection | `08ffbe81cbe512ac9b1005359f213bdc5f8872c4ce383413e0762022d6f761ba` |
| Passing interactive control | `b003e9a2362aface8125f0e0fb167d6b81df19dc7da639facae5976c7a19bb5e` |

## Keep test data out of existing profiles

The guest activity exposed a fixture defect. A fake UI settings store
does not redirect a workspace session. A temporary session alone cannot
redirect recovery for an independently created file. On first access a
fresh recovery actor can rewrite an existing ledger, even if the expected
draft does not exist. An empty test profile or a warm process hides this.

At 4137b5fd, start with a **disposable** guest containing a valid synthetic
legacy session and recovery ledger plus a completed MostlyText installation.
Keep the ordinary app closed. Launch each selection in a fresh process.
Before and after exit, enumerate the regular files in both Application
Support roots. Compare relative names, SHA-256, file numbers, byte counts,
modification times and change times. Wait past the 300 ms debounce before
the final comparison. In this guest all three selections passed their
functional tests while failing the storage comparison.

| Selection | Observed before repair |
|---|---|
| ExternalFileControllerBindRetryFlowTests | The recovery ledger's file number changed from 539462 to 544307. Its size stayed 2,701 bytes. |
| closePromptSaveWritesAndCloses | The legacy session was replaced and a recovery lifetime retired. |
| inactiveInsertionNotifiesBeforePublicationWhileTextEditsDoNot followed by WorkspaceSaveAsContinuationRaceTests | A six-byte draft matching `edited` appeared. A callback retained the store until autosave. |

[The paired fixtures](https://github.com/Joncallim/mostlytext/commit/043c9d1701d9549b38e16ebea06f5eeb3c1b2c80)
send session and recovery data to the fixture. The store and its documents
share one temporary recovery buffer. Tests clear observers on exit.
A follow-up review identified more paths into the existing ledger.
Of 51 further fresh-process selections on the original sources, 12
changed the ledger. Selections overlap. Those include opening a missing
file, restoring without a buffer, saving with a specific encoding,
queued saves and renames.

[The remaining fixture repairs](https://github.com/Joncallim/mostlytext/commit/a95fa1cc23b4c198c8dedda5d0928ab1be6e5524)
are confined to package tests. No production code or app tests changed
after 043c9d17 in this comparison. The independent recheck found no
remaining P0–P2 in these paths. The optimized package passed 25 comparisons
in separate processes including all 12 changed selections, the close and
observer cases, and the complete WorkspaceTests selection of 342 tests
in 54 suites. Neither profile changed. The Release app selection
on the same guest, built from 043c9d17, passed 13 separate selections
(including the binding retry twice), the two Save As window publication
tests, then the 67 tests across 15 suites. These groups overlap. Each
comparison preserved both profiles. The executable's SHA-256 was
`c6cd463605a9257b770aa49e9dbca39fc835c7dde8896fa1cad6938d5e2228e9`.

Preserve setup failures separately. An initial Release test compilation
lacked testability. The app projection initially omitted the existing
scroll view helper. The first guest package launch lacked the Testing
framework search path. The first attempt to loop over app selectors
misquoted an alternation and failed before test execution. Enable testing
for the locked package, include the same helper as the Xcode test target,
set the framework path inside the guest launcher and quote each filter.

| Local log | SHA-256 |
|---|---|
| Original ledger checks, first group | `c94cee75172fbf00798e2d1b47ab27ef5d2f6e143cfc0a12759aa59868c9c4ce` |
| Original ledger checks, second group | `e6ed47d5fd5b2a6c3c2da5a4c9e19b604de8adcaff9512e0f1edd34322383914` |
| Original file URL cases | `3d91f89e10cf6c3648572561bfdfd15bc010a68dbc997a0b19b02d5c1e12599f` |
| Final package comparisons | `3b9ea7d9326d7992f854f2e1e51b6fabab1854ab13dce016b9627c010b4f2dae` |
| Isolated app comparisons | `4fde53b014852667c6576fe4fa63989bb7e92842cebbce1ad473758ca72b9d78` |
| Combined app comparison | `11241bd7acffeebed197bf33b6b76299eb5bc18a9b652153e93775302706d611` |
