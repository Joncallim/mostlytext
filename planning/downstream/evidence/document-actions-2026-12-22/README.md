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

Hosted tests of the final branch, signed launch, actual keyboard focus,
VoiceOver, split Preview movement, migration, conflict and recovery
acceptance remain separate. Keep the release issues open for their other
conditions.
