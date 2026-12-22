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
