# Document actions during file changes and restoration

A file chosen before a delay can have a different owner afterwards. The
app now checks the actual document or directory at the point of use. An
unreadable recovery copy keeps its original session available for retry.
Closing a restored tab or opening the same path from the command line
must leave one live editor and one correct waiting command.

This is focused engineering evidence for [#17](https://github.com/Joncallim/mostlytext/issues/17),
[#8](https://github.com/Joncallim/mostlytext/issues/8), [#6](https://github.com/Joncallim/mostlytext/issues/6)
and [#16](https://github.com/Joncallim/mostlytext/issues/16). See the
[ownership and retry rules](../../document-action-ownership.md).

## What failed and what changed

The first column names an input with the regression in place. The final
test runs below include the repairs. The [run index](results.json) lists
the tested directory tree, input changes, result digest and outcome. A null
matching source denotes a local intermediate snapshot with its own tree
and patch digest. No intermediate run qualifies a later commit on its own.

| Before | Observed failure | Change |
|---|---|---|
| `a0dde063` | A local filter could receive input after the document or composition changed. Open Recent could promote a different file at the selected path. | Capture menu and palette inputs synchronously, revalidate the live editor before dispatch and verify the selected file object through admission. |
| `7c5365f8`, `b481a4d1` | A held folder result moved the caret after the root changed. A replaced root or stale queued folder could also retarget an existing window. | Retain the selected physical directory and request. Revalidate on load, adoption, presentation and reveal. |
| `c07d6341`, `924ab557` | A mid-copy substitution restored before the final observation could supply the wrong bytes. A pre-cancelled filter could start. A read error could be classified as end of file. | Read through the same regular-file descriptor checked before and after copying. Distinguish read failure from short reads. Refuse cancelled launches. |
| `924ab557`, `fc79788a` | An unreadable draft could disappear from the next session. A sibling backup could interfere with recovery. A command during Welcome could restore one dirty document twice. | Admit the frozen launch records together. Distinguish absent from unreadable, preserve retry, and hand off clean files once. |
| `0d13bb49`, `1254aff3`, `c95e8947` | A waiting command and Welcome could open two editors. Atomic replacement changes the serial queue key. Closing the visible editor then left the command waiting. A closed tab reappeared when the next file loaded. | Check for an existing editor after the read and folder load. Bind the wait to the winner. Resolve live tab hosts at attachment and activation. |
| `d036c1b5`, `1254aff3` | A stale Markdown row selected unrelated text. Canonically equivalent JSON edits lost navigation. Old Markdown work erased the new JSON list after Save As. A prior file selection survived Focus Outline. The .mkdn suffix took the wrong Preview route. | Tie navigation to source, row version and active editor. Check the current format, lifetime and session after suspension. Clear old file selection and handle all five Markdown suffixes consistently. |

## Reproduction and scope

- Product revision `29e5b5df4ed7447d39dee245d13083b96f602006`.
  Directory `MacDown2` has tree `e7883959c903771b709059aa65c82c49f7328955`.
  Includes the workspace edits from [#480](https://github.com/Joncallim/mostlytext/pull/480)
  and composition fixes from [#484](https://github.com/Joncallim/mostlytext/pull/484).
- A locked Debug build in a scratch directory placed [these tests](suites.txt)
  in the app module. Two of these fixtures normally run in package tests. The test entry
  ran Swift Testing serially with a real AppKit event loop in an isolated
  arm64 macOS 26.6.2 (25G83) guest. It refused execution outside the
  designated virtual Mac and user, or with the owner home present. This
  exercises real windows, text views, filesystem and the command receiver.
  The scratch entry point does not exercise the public executable's launch.
- Three separate processes passed 183/183 in 83.677, 79.138 and 66.902 seconds.
  Transferred Debug archive SHA-256
  `382e6c6ce1cd2385508ef9d1d21c41c698ec01ab5e1481f04a992d71d43278e9`.
  A separate Debug package run passed 810/810 in 125.706 seconds. It used
  byte-checked source and test directories for FileCore, FileTree, TextFilters
  and Workspace, their package definitions and JSONSupport in a reduced
  local package with forced resolution and serial tests.
- The integrated optimized package tree `426d5374580fbd359cba5eab2f2785514440e975`
  passed 313/313 Workspace tests and 192/192 Outline, JSON, Markdown
  session and Preview link tests in the guest. One of the 497 file and
  filter tests failed there. The French catalog test invokes Xcode's
  `xcstringstool`, absent from this clean system (exit 72, three assertions).
  The same Release test binary passed all 497 on the build Mac with Xcode
  and the source catalog available. Both executions remain in the index.
- Changed Swift sources passed strict lint and format checks. Separate
  source reviews identified the atomic replacement, closed-tab and format
  races. The reviewers found the corresponding repairs addressed those
  sequences. No sign-off on the final release is implied.

## Earlier failures retained

- An initial unstacked run crashed in the AppKit alert retirement path.
  The isolated retry passed. The 74 compared symbol frames match the
  workspace crash addressed in #480. Crash report SHA-256
  `d655dda7dd4d00f47cf28b7664dd6559b60279f53543beff030e2667d0d2e8b6`.
  After integrating that fix, a 105/106 run failed when a test competed
  with the actual Find bar to update matches. It now awaits the live
  search generation. Subsequent repeated runs above cover both paths.
- Early fixtures included a wrong folder, a redundant URL spelling check,
  a key-window assumption and a direct close that skipped user recovery
  retirement. Corrected cases reproduce the product defects independently.
  Early test builds also required optional parse handling and main-actor
  isolation of a test outline.
- AppKit reported table delegate reentrancy during folder search tests
  (one, two and two warnings respectively). A similar [older observation](../ci-timing-2026-10-18/VALIDATION.md)
  predates this change. These tests completed with the expected selections
  and file contents. The warning's underlying cause is unproven.

## Installed keyboard and command checks

A Markdown file had five lines and no final newline. Start at the
beginning with the sidebar hidden. Press Control-Command-O, Down,
Return and Save. Verify the saved file and the session after quitting.

```markdown
# First
Body under first.

# Second
Body under second.
```

| Input | Observation |
|---|---|
| Release integration with `29e5b5df` | The first row was selected but the editor kept the keyboard. Return inserted a newline after the first heading, 54 → 55 bytes. SHA-256 `ede182ffbee574122485bc9c5236e75a510c188ec7e04316f934ea0b8226a17c` → `f92988d5561f5632d3951da4785806c50cd87e2f3c82cacdd84d6cde5c467122`. Undo then the visible-sidebar control left the original intact. |
| Local trace of that integration | At consumption the list had a hidden ancestor and zero visible width. It was 220 points wide about 43 ms later with the editor still first responder. With the column already visible the table became first responder. The trace also reproduced the same changed digest. No tracing code ships. |
| Release integration with `5d8782ff` | The list took the keyboard on reveal. The saved Markdown bytes matched the original. The line 4 selection persisted at UTF-16 offset 27, length 8. Repeating from the top of an object with keys one and two selected the first scalar `true` at offset 11, length 4. JSON SHA-256 stayed `0660aadf72732a247243d3aed6aaa8cb32ba4dec52ff034f920ec9a31c20c2d5`. |

Both installed tests used the same macOS 26.6.2 guest, real keyboard
events and separately copied, ad hoc signed ordinary Release apps. To
reconstruct the inputs, start at `0b4f9c03`, merge `42938861`,
`eb7d8da4`, `b667ab9f`, then `29e5b5df` in order. The resulting
MacDown2 subtree is `7de5169440deb76a8f68c0f6b007b3527397f77d`.
Merging `5d8782ff` on top gives `faf3f60bf5c92906e614cdd5d2b75155b09b61e4`.
The respective installed executable SHA-256 digests were
`7be08893daa6fa505ce03015632e2bc67cd97ab5567b479e04fc53d0ed9a310e`
and `0eaa7dad2ed6e441392de043d7cf76a83f761d01eafb9dc2b5e4d312f4aeb766`.

The earlier integration also ran Toggle Sidebar and four local executable
filters from the palette. Select `beta`, convert to `BETA`, save and undo.
The original file SHA-256 changed from `c15e0539da8e768a340d99b74a3ff61b56bea6b7828b5888927fb531a45914eb`
to `4ffe5f97e6ac89930bd7224f71964a6c9b3c57876f2a4e5ffbcc68685871929d`
and back. An exit-7 refusal and a 30-second filter timed out or failed
with their respective alerts and no file change. A five-second filter
superseded by Upper never replaced the newer result. With two separate
windows a delayed conversion changed `window` only in its original
document. Undo restored its digest. Closing that window during the next
conversion left both originals intact. Final candidate repetition remains
required for [#8](https://github.com/Joncallim/mostlytext/issues/8).

### Additional controls and first failures

- Mounted first-responder checks against the earlier product also passed.
  They did not rule out the keyboard failure. An experimental cold-table
  fixture timed out waiting for a hidden JSON view before exercising focus.
  A nested Swift Testing macro did not compile. Both were replaced with
  checks against the actual keyboard destination.
- The SSH entry point had no active application. Explicit key-window
  checks failed there. Foreground launch through macOS Launch Services
  exposed an independent failure when composition began during a pending
  handoff. The repaired code checks the current input client before focus.
- At `5d8782ff`, a fresh foreground process passed 12/12 focused tests.
  Three further processes passed 186/186 each in 77.958, 73.435 and
  66.613 seconds. The same isolated Debug test method described above
  used archive SHA-256 `5963883a4951fd9b366818d8b606ba81d7862f937d2a46e45b5c17e17d042bf9`.
  The folder search table warning occurred zero, two and two times.
- Independent source review found no further P0–P2 at this boundary and
  requested a stronger wait for the UI test. The test now waits for both
  displacement of the editor and a hittable heading before sending Down.
  It checks exact text and selection. The initial source inventory refused
  the changed bytes. After review only that test file's digest changed.
  All 38 original behavior IDs, one supplemental declaration, six extra
  journeys and the earlier discovery records are preserved.
- The localization guard caught two moved Untitled references. Their
  original routes and labels were checked before refreshing the recorded
  positions, source hash and file count. All 75 localization controls
  and both compliance modes passed.

The hosted UI method, signed launch, VoiceOver and the full private
candidate journeys are separate checks.

## Settings, initial status and keyboard focus

The second ordinary Release integration above exposed three independent
issues. Open a file ending with a newline. The editor showed its caret
on line 11, but the status said line 1 until typing. The first inserted
character appeared on line 11, confirmed on disk. Undo and Save returned
the exact original SHA-256. In Editor settings the current system family
was missing from the menu. New Tab and New File showed a blank editor
but accepted no typing, even after 15 seconds. A click followed by typing
worked in the same editor. Both split and editor-only layouts reproduced
the failure.

A scratch Debug target ran the affected production window code in the
guest via Launch Services. The entry point starts Swift Testing with
serial execution. It does not exercise a signed startup.

- On `9cdce88f` there were five failures in 37 tests. The font list
  omitted the unavailable and system choices, the remounted status
  returned location and length zero instead of 13 and 5, and both new
  windows and tabs failed to take the keyboard after recovery admission.
- The first change fixed the font and selection only. A local trace
  showed SwiftUI changed the responder on its own, before the text
  view belonged to the window. Waiting for admission and attachment
  passed all 37. An additional held test then found a direct controller
  close could publish the document into a closed window. One failure
  in 59. Reject closed owners in addition to detached ones. The
  subsequent run at `bbec9276` passed 224 tests in 32 suites.
- Independent review identified early ordinary typing and a layout
  change while focus was queued. The two additional tests in
  `47ac70c6` had four failing assertions. A printable key could disable
  all later typing, and Preview Only followed immediately by Editor
  Only left a queued focus request alive. The updated window rejects
  unclaimed typing with an audible alert only while creation is pending.
  It never records or replays events. Once attached, the editor can take
  the current key. Explicit navigation, marked text, text fields, sheets,
  mouse selections, loss of key status and Preview Only take precedence.
  All seven window settings methods and their argument cases passed.

### Separate installed controls

With the same guest process (PID 26089) the font size changed from 13
to 16, indentation from four to five, and invisibles and dark appearance
changed live. The block directive option changed the presentation of
a closed `@Note` with an inner heading. Settings switched the default
layout of an existing tab without a local override. The former label
“Default layout for new tabs” was too narrow. The PDF default selected
a one-page export containing the heading, paragraph, changed price and
both tasks. Its SHA-256 was
`a9831e3ca0a2a1444f76f72871ba8385c77c0177ea8ec0c4b67a3488298f7665`.
The format preference left an existing UTF-8 file intact. After the
explicit click above, saving `after` in a new tab produced UTF-16LE
with a BOM, 12 bytes. The four original source hashes matched after
reverting the test edits and the preferences were restored.


### Rapid typing and the first layout

Release integration with `463301aa` showed the correct line 5 column
19 on first display. The eight-character heading selection survived
Preview Only and a return to split view. The session later contained
location 27 and length 8. The font menu showed SF Mono, accepted Andale
Mono and returned to SF Mono. Switching the default to Editor Only
affected the ordinary tab immediately and left the explicit split
override intact. The original default was restored.

The first New Tab produced `yped` instead of `typed` without a click.
Typing again worked. The next three tabs and a new window worked.
One saved file was exactly five UTF-8 bytes, SHA-256
`2259e961582c9ae17235db655c751ddb198605c3bea788a4170a8baa3511c614`.
The first miss remains a failure. A local instrumented build recorded
timing, key counts and focus state only. It did not capture key content.
In a faster reproduction two refusals at 284 and 339 ms preceded
admission at 344 ms. The three subsequent events reached the new editor.
This establishes one loss mechanism. There was no trace of the original
single-letter miss.

- The control in `f62c18fc` found that neither new window nor tab
  was even in the creating state when first shown. `ac47e9dd` fixed
  this and passed 226 cases. The ordinary typing check worked, but
  installed fast typing still produced only one, zero and three
  characters out of five in three separate trials. The event sent
  immediately after completed admission passed separately.
- `97a6ec2f` starts preparing the same managed recovery lifetime
  concurrently with the native window presentation. This exposed
  the first event arriving before a text view existed. The two
  previously passing post-admission cases now failed. At `e9c54935`
  the first key finishes pending layout in the new window and the
  original event reaches the live editor once. All eight settings
  tests and their argument cases passed. An actual storage delay
  still shows creation in progress and declines typing until the
  document is safe to edit. An unreadable ledger must never result
  in a writable tab.

The first [hosted Debug test compilation](https://github.com/Joncallim/mostlytext/actions/runs/51126342872/job/157885039757)
at `a2bb2a49` failed before any assertions. The callback in
`OutlineActionOwnershipTests.swift` was receiving a main-actor
window on a nonisolated function type. The scratch target compiled
fixtures into the app and did not catch the module boundary.
`8a732483` explicitly isolated the callback. The separate, locked
Debug build for testing then succeeded. The unused result warning
in `GoToLinePanelTests.swift` and transitive module scan warnings
remain. A standalone typecheck initially omitted the XCTest Swift
overlay. With both Developer framework and Swift module paths,
the Swift 6 check passed. When both split transitions gained
geometry checks, the pinned UI declaration guard refused the changed
bytes. Only the reviewed Outline file digest changed. The same
38 original behaviors, one supplemental declaration and six
additional journeys remain.


The three further installed Release integrations above used these
additional commits on the previous recipe, in sequence.

| Added source | MacDown2 tree | Installed executable SHA-256 |
|---|---|---|
| `463301aa` | `05a29fbdd5aecc1099b1ed30602f928aefe0b2bb` | `a4beeb0044413a8c9b2b087e981ab6851044a8e69fad9448aba583b12a3f3537` |
| `ac47e9dd` | `a11130e5cad1eaf5949df193eae0cfff18f7be84` | `f798c86f5532bcf657087b593f50e0ee33e1be5d25430331ef7b63fda02df358` |
| `e9c54935` | `823d6c2d89a26a792b209d6e1671c254ab37cf8a` | `dda96a50eb30df830419e57b62cd2e8047d5ebce7eb8b5f7d87930d1711a1975` |

On `e9c54935` the isolated serial run passed 227 tests in 32
suites in 88.554 seconds. The existing AppKit table reentrancy
warning appeared twice during folder search. Separately the Debug
FileCore, FileTree, TextFilters and Workspace selection passed all
811 tests in 131 suites in 125.729 seconds, including refusal of an
unreadable ledger followed by successful retry.

### A delayed open can receive the next word

In the installed integration with `e9c54935`, open the same 54-byte
Markdown fixture via Launch Services with eleven unsaved drafts
to recover. Issue New Tab during startup and type `typed` after
850 ms. The session had a new empty draft before the requested
file. That file had cursor 59 and the visible last line ended in
`.typed`. Undo returned it to cursor 54. The on-disk SHA-256
remained `ede182ffbee574122485bc9c5236e75a510c188ec7e04316f934ea0b8226a17c`.
Once startup settled seven further sequences, including tabs and
windows with a 50 ms pause before typing, all received five letters
without clicks. These pauses describe event delivery, not highlighting
measurements.

The controlled cases in `ApplicationOpenOwnershipTests.swift`
use the ordinary coordinator, document windows and keyboard dispatch.

1. Hold restoration while a request for the same URL twice is
   pending. Create a new window or tab, then resume the older request
   for a new or existing file. Before the ordering change all four
   combinations failed three assertions each. The file became key,
   the draft stayed empty and `Original` changed to `Originala`.
   All four then passed with a subsequent deliberate open as a
   positive control.
2. Releasing a real unsaved draft first produced one additional
   key-window failure. Both full and unsaved-only restoration then
   preserved the new window, recovered text, folder and disk bytes.
3. Independent review identified a deferred Welcome path. Both
   Start Writing cases failed three assertions each. A previous
   active dirty tab received `unsaveda` or the clean file received
   `othera`. Both cases passed after checking the foreground window
   at each deferred read and final activation.
4. Closing the newer window before releasing the request initially
   kept an older, unrelated editor in front. One failure. Compare the
   generation of the actual live document window to the original open
   request so only a newer document keeps priority.

SwiftLint initially rejected an overlong open method. Native tab
placement now stays in the coordinator's existing presentation method.

## Protecting drafts while Welcome or a folder action is waiting

At `4ee8994b` the isolated foreground Debug run passed 231 tests in 32
suites three times (150.546, 95.655 and 85.907 seconds). Each run logged
two AppKit warnings about reentrant table delegate work in folder
search. The earlier file-open, draft, restoration and newer-window
regressions passed. The locked test build, 72-file lint, 75 localization
tests and both compliance checks also passed.

Independent review of local integration `08e27555` then found a separate
recovery risk and two paths which could take ownership of another
folder. That integration was set aside before installation. Its product
tree was `2640b482ec1d3c2f54f2b9471ab1b499e51d4620`, with executable
SHA-256 `6a02ee1d45a90f66192fdf23c3991a67e0115615df3282406734144a133be4f0`.

### Quit or open a file before restoring the previous session

Hold a dirty tab containing `unsaved` over a file containing `on disk`
and a second clean file. Create a draft, autosave, quit and read the
session using fresh stores. Also open the first file from the menu
while Welcome is waiting or within the initial 200 ms grace period.

* Ten assertions initially failed. The old recovery record could
  disappear, or the app read the disk text and created two owners. The
  first repair kept both drafts but still lost the deferred clean file
  in two cases. A separate fixture used a direct close and skipped
  retirement registration. Using the user's close action and waiting for
  retirement corrected that one failure.
* Save As could still overwrite either reserved path. All ten assertions
  for those two destinations failed before the guard. Reserve both the
  dirty file and clean destination until a live editor takes over.
  A different destination stays writable.
* Settle restoration before entering the existing per-file open queue
  or publishing a new nonempty session. Keep the original clean records
  until claimed by explicit file open or by their deferred tab ID.
  Invalidate stale snapshots. The focused launch run passed 35 tests
  across three suites, including failed reads and unrelated Save As.

### Changing the target of a folder alias

With a queued or applied folder, redirect its alias from A to B before
creating a session. Two assertions originally failed. Check the identity
that was actually chosen, verify the returned bookmark resolves to that
object, and omit an invalid association. An unchanged alias is retained.

For a nested link, hold the watcher and select a row under `group`.
Leave the link alone or change it during the open queue or after loading.
Use another same-named file under B. A fixture first needed explicit
main-actor isolation. Twelve assertions then failed across six changed
cases. Search, Quick Open and the file tree could open and remember the
wrong file. All nine combinations passed in a 22-test run after checking
the file and directory on resumption and publication. A second selection
passed 12 tests including queued and applied bookmarks.

Review identified a harder case. Put a hard link to the original file in B
and redirect the folder while a search selection is waiting for layout.
The pending reveal moved the cursor from `{7, 0}` to `{0, 6}` despite the
change of folder. Both assertions failed. Carry the indexed parent with
the result and check the original directory again before moving the
cursor. This avoids a filesystem query for every ranked row. The mounted
test covers the actual delay, including the unchanged positive control.

### Verification of the combined changes

Product source `24854c5c35fee7ab2a935d24215f11a6dbe5448c`,
`MacDown2` tree `b77998e1fb26d555ab57a03df4819163509d98f8`.
The source patches used by the guest and package runs match the committed
changes from `9b7e0536`. The remaining inventory change records two moved
localized window titles with the same translation paths.

* The Debug package selection passed 984 tests across 157 suites in
  115.224 seconds. It added TextSearch to the four package groups above.
* A locked Debug build for testing compiled the stock app, app tests and
  UI tests. It retained existing module dependency warnings. No app was
  launched on the build account.
* The localization suite passed 75 tests. The first string ledger check
  caught the title offsets and stale hash. Rechecking the affected sites
  and source count gave 61 unchanged routes over 830 inputs. Lint first
  caught a 252-line test type. Moving the new cases to an extension
  preserved the limit. All 80 changed Swift files passed strict lint.
  Tree and strict release compliance both reported zero unverified items.
* Independent source review found the outstanding draft, bookmark, open
  and delayed selection findings addressed. Signed verification of these
  changes stays open.
* Repeating the isolated foreground procedure with these
  [42 test sources](expanded-suites.txt) yielded 241 passing tests in
  33 suites in each of three fresh processes (139.929, 147.415 and
  120.583 seconds). The transferred archive SHA-256 was
  `aba7456f773655b75a1cb3c966b525aba22c260bf817b09c15bd43812c958c4c`.
  The runs logged 8, 8 and 8 AppKit table reentrancy warnings during
  folder search. These warnings also occur in earlier navigation controls
  and remain under observation. No assertion failed. Full stock app and
  signed distribution checks have separate results.

## Findings from the integrated private build

The independent file and rendering reviews covered local integration
`4445eb894a561c97e5658500286e0d4533651b0a`, tree
`5d2828abed134bbd1c8666b3881edfe9aa8b88f3`. The installed
[build 6 control](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-7966448705)
also exposed a covered update prompt. These are private engineering
checks. They confer no release or public feed approval.

| Finding | Failure before the fix | Remedy and control |
|---|---|---|
| Save As during another open | A read held before publication lost the original file. In the other order, opening the newly written file before editor handoff created two controllers and two session records. | Reserve both read and write destinations. A reader waits for a writer, then checks the live owner again. A writer refuses a pending read, another writer or a destination still owned by recovery. Exercise a hard link and verify cleanup after a failed write. |
| Piped text during Quit | A rejected command's hidden draft reopened. An intervening ordinary session write could include it too. | Only the admitting writer sees its staged tab. Recheck admission before writing and bind the receipt and editor in the same main-actor turn. Restore the result with the real session and recovery stores. |
| Uncertain write result | A store that persisted the exact session but reported failed verification rejected a recoverable pipe. | A single fresh, authoritative read can confirm a matching complete session. Require equal field encodings, including tab IDs and epochs. Preserve refusal on unreadable, partial or competing state. Do not write over the other session. |
| JSON outline | A 4 KiB key and 512 elements produced 2,104,725 identifier bytes. Two longest-path checks measured 4,103 and 449 bytes. | Compact paths only when they would exceed 128 bytes. Preserve source offsets, label spelling, collapse and sort behavior. The 514 identifiers must fit in 65,792 bytes. |
| Markdown reference expansion | 300 paragraphs repeatedly materialized one definition, exceeding 1 MiB. Seventeen individually oversized inputs could also keep copying the same nearly 64 KiB prefix. | Bound replay bytes per plan to four times source size, with a 1 MiB floor and 8 MiB ceiling. Charge each materialized prefix even if its projection fails. Retain literal source on refusal. Later independent small blocks remain eligible. |
| Heading and equation navigation | Selecting an unchanged string for reconversion did not change source identity. Five direct and delayed cases still jumped or lost the marked selection. | Consult marked text on navigation and deferred delivery. Retain active composition, the selection and the first responder. |
| Startup and updates | On second launch the restored sample covered consent. A delayed Finder open while Quit was cancelled could do the same. | Wait for actual startup, restoration and document work. A cancelled Quit must also wait for queued opens. Leave the production feed, signature requirements and the user's choices intact. |

The JSON controls failed three assertions. The first combined guest
regressions failed 22 assertions in six tests. The second failures
involved rejected replay, cancelled Quit and indeterminate publication
(four assertions across three tests). The latter two log SHA-256 values
are `f59712d5564553e137dd67620b0a4546f5ee0fedab2e7d5d80d82ab89f2e01e4`
and `6b1786a36768442adfb58d272fa28c9764b65c6e01b537943b93eeeca9011d60`.
The first corrected CLI build was missing the explicit Workspace
import. The compiled correction is `c2b800211ab7e9b4ca4c1034ec491e4305c25d22`,
with `MacDown2` tree `ec71d31301cb5d5281339ea7cd778ee0fa6ea1af`.
The isolated foreground harness uses this exact tracked change on
`f968c446`. Its input diff matched the committed patch byte for byte.

* The selected package sources and tests passed 1,093 tests in 171
  suites in both Debug and Release. After adding the authoritative
  readback to the session-store protocol, the affected Workspace tests
  passed 314 tests in 53 suites in each configuration. The prior JSON
  selection also passed 109 tests in each. Counts overlap.
* The standard locked Debug build for testing compiled the app, app
  tests and UI runner. The corrected focused foreground run passed
  19 tests in five suites. Its archived log digest is
  `047a685ce3d88d52b977b3ea07927768cd2b560fc40d926d8af5809427f79f3d`.
* SwiftFormat and strict lint covered 96 Swift files. The first string
  ledger check refused four changed locations. All 61 reviewed routes,
  literals and their dispositions stayed the same. After updating
  positions and two source hashes, 75 localization tests, catalog
  and rendering checks and both compliance modes passed.
* Independent targeted re-review at `425292c0` raised the three
  second-round cases above. Re-review of `f968c446` found no remaining
  release blocker in those changes. Separate native evidence is still
  required for the actual Sparkle prompt, upgrade and final candidate.

The [hosted heading job](https://github.com/Joncallim/mostlytext/actions/runs/51155485070/job/157986829043)
passed 70 tests and failed the receipt verifier expecting 69.
[Its log](https://github.com/Joncallim/mostlytext/actions/runs/51155485070/artifacts/17591362594)
exercised all five suffixes. The verifier now requires 70 and that
specific five-case pass. The shared app selection likewise requires
33 tests across ten suites and the five added composition cases.
Local predicate controls rejected the old counts and missing cases.
The independent hosted executions retain their own verdicts.

The three full foreground selections on the corrected test host each
passed 269 tests in 38 suites (140.881, 127.886, 128.717 seconds).
AppKit logged 8, 8, 8 reentrant table delegate warnings in those runs.
The folder search warnings remain recorded. The tests did not assert
that the warning was resolved. [Input trees, run hashes and scope](after-review.json)
identify the affected suites. A null source match means an intermediate
uncommitted fixture or patch. It carries no final qualification.

## Review of the installed file and navigation paths

A pending file read must preserve typing in a newer window, and an
unrelated file appearing at an old path must never become the recorded
recent document. Selection changes must leave source metrics alone.
Preview and export must consume the same fenced content. These controls
come from the integrated build 7 review of issues #17, #6 and #11.

The starting product tree is `52ca6dbce44f93e44da4b0ba2a935b5c7d698d1b`.
Its app, FileCore, FileTree, TextSearch, editor and Preview owners for
these changes agree with [the branch before this review](https://github.com/Joncallim/mostlytext/commit/8d4b43a92606d907a5de0c505dd446f071146ee2).
The private signed image remains the before control.

* **File identity.** Carry both the predecessor and the published revision
  across the existing save and folder replacement callbacks. The predecessor
  belongs to the serialized write lane, or to the reviewed destination
  for Save As. No creation or no-op may refresh an old bookmark. A recent
  entry must be bound to that predecessor, and the selected path must still
  name the published file when the new bookmark is recorded. Bind ordinary
  file-open promotion to the revision actually loaded in the editor. Preserve
  bookmark encoding, intentional file reauthorization, stale-entry refusal
  and all external-writer checks.
* **Focus.** Carry the existing creation sequence from a Preview or Recent
  action before it schedules a task, through loading and focusing. A later
  live editor keeps the keyboard. A closed one no longer competes. Keep
  the existing bookmark and load admission checks and tab policy.
* **Status.** Use current-revision grapheme counts for the full selection
  and the last column of a single line. Bound partial range work for long
  lines and selections. Show the existing pending indicator until those
  metrics are ready. Preserve grapheme, line ending and encoding rules.
* **Diagram bodies.** Carry the Markdown parser's decoded code block
  alongside the unmodified authored source for diagram rendering. Bind
  reuse to the same input. Preserve source fallback, editing ranges,
  request limits, isolation and the four shipping diagram tags.

Before changing behavior, run the former paths with held opens, reused
paths, fresh and no-op folder writes, counted reads of Unicode text, and
parser-backed fences. Verify the same routes after correction. Include
ordinary successful writes, old work arriving after newer actions and
native rendering controls. Preserve the hosted and installed reruns as
distinct observations. No package upgrade, new service, resource
permission, timing waiver or new public distribution is part of this change.

The same review identified a Find drawing edge when cancelling marked
text in a document with an active query. Keep the existing search model
and composition observer. On an untracked edit, update the search domain
before drawing. Only restore ranges for an exact live, unscoped result
outside composition, with no selection, scrolling or navigation. Prove
that a different equal-length commit still clears the old ranges. Avoid
materializing the document on incremental editor notifications.

### Readback and queued work

Review of the changes exposed another publication boundary. A successful
conditional swap alone cannot prove the destination still names its
stage. Reject an intervening file object after ordinary Save and Save As
even if the bytes are identical, as folder publication already does.
Also check a writer that restores the old bytes in place. Once a
conditional exchange has finished, treat any failed verification as
an unconfirmed write without automatic retry. Preserve the draft and
the external file. Let consecutive app writes follow
only proven predecessors, including a superseded result whose exact
successor has already arrived. Never infer a chain from filenames.

A status request can also arrive while an input method owns temporary
text. Defer that request until composition ends. A no-op replacement in
an active search must retain current ranges without moving the caret.
Keep the syntax highlighter in charge of its existing callbacks.

### A delayed session save and two identity checks

The third consecutive guest run at the input-fix stage caught a second
session write. A hidden window scheduled it while setting its initial
title. After a refused pipe this timer could erase a session that had
just been published. Drain the timer to check the persisted session,
including a competing writer. Only registered live window observers
should schedule these saves. Open, restored and accepted windows still
schedule publication after registration. Keep the explicit interleaving
where a real visible window autosaves during a pending command.

For Find in Selection, retain an unchanged result only across a tracked
edit that preserves the exact domain and content. Never restore a lost
scope. For Recent Files, a spelling through a symlinked parent can admit
a pending receipt. A verified chain and two current identities are
still required before changing the persisted bookmark.

A pending save from a visible window is distinct from the hidden
window's initial timer. Hold it before snapshot capture. During a pipe
admission the writer can report failure while a different writer's
session is already durable. Retire only the pending task if the store
has changed or cannot be verified. A refusal with the same authoritative
session or still-absent file must leave the visible save intact. New
edits can still schedule their own save. A matching complete readback
of the attempted session continues to confirm it.

### Hosted regression boundaries

The first hosted app run on `8d4b43a9` reported six issues
in 942 tests. The cancellation checks must reject at the observed file
load or root rebuild, even if the coordinator now checks permission to
continue at an earlier handoff. An outstanding cleanup belongs to the
live document. Preserve that retry target and its last session before
attempting a launch read, then check again after any suspension before
publication. Save As keeps its existing exemption for the publishing
model only.

The native heading case for 東京 found the previous case’s Target link.
Treat the coordinator’s launch session as part of each window fixture,
including folder navigation. Confirm window ownership in the native
client and retain the actual link press and visible text checks. The
large Preview test reached the end of the scroll range and timed out
at the last heading. Record the other predicates before attributing it
to the same cause. Keep the time limits and required navigation intact.

A local reproduction separated two causes. Even with one key window
and the right last heading painted, the retained source selection
stayed at the end of the document. Restore the source selection for an
explicit Markdown **Outline** action on an exact, idle, detached editor.
Use only the active document and already retained system. Do not mount,
focus, flash or animate hidden content. In-document table-of-contents
links retain their separate Preview-only contract. Test both a matching
source and canonically equivalent but different bytes.

A recovery directory deliberately replaced by a file is a read failure.
The relaunch must block all publication while it is inaccessible, keep
the last verified bytes, then recover the original draft on the same
store once the obstruction is removed. The live termination action
must still point at the exact window that can retry cleanup.

Another window can finish a save while a session write is awaiting
recovery. Cleanup can become pending without changing the saved text,
generation or tab. At the last suspension, check the current retry
owner again before publishing. Test the real failed removal, the
unchanged prior session, the target and the successful retry.

[The results and first failures](current-review.md) cover the file,
input, recovery and navigation changes through `18e6221f`, including
the combined optimized guest run. [Digests](current-review.json)
identify the sources, suites, logs and screen captures.
