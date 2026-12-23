# Restore the reading position in split Markdown windows

## Failure and existing ownership

The [external-file run](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-7973823008)
found the same failure on a clean quit and an interrupted conflict. The
saved line-150 selection returned. The editor displayed lines 143–163
while Preview showed the first heading indefinitely. A wheel event brought
the two panes together. The file bytes and draft were intact.

On main `f68b7db1`, the coordinator restores the selection and vertical
offset before showing each native window. The editor can consume its
pending offset before installing the scroll observer. A report before the
parser or Preview map is ready can also drop the initial position.
Replaying a wheel event after a timer would race user navigation. A caret
can be far outside the visible region.

## Design and acceptance

* Keep the session schema, per-window editor and Preview owners, native
  tab restoration, offline parser and existing block geometry. Translate
  the actual mounted editor's top into a source line on the first matching
  Markdown frame. Use the existing reanchor path for both ordinary and
  paged Preview. Read the live viewport, including clamping after shrink.
* Do not set an editor selection, move focus, add a full-document layout,
  start a timer, force an extra parse, or turn layout into user input.
  A later user action takes precedence. An inactive, detached, replaced or
  unrelated editor cannot supply the position. Preserve independent
  Preview-only reading and pending explicit navigation.
* Exercise real session restoration in a native split window before and
  after the change. Require a nonzero editor position, unchanged selected
  text and agreement with the actual visible Preview through settlement.
  Include a short clamped source and the paged path. Recheck ordinary
  quit, interrupted conflict, tab switching and a subsequent scroll in
  the optimized app. Retain the first failures. The isolated engineering
  run does not stand in for the frozen signed candidate.

### Keeping a reading position while the editor is hidden

The first fix restored a split window correctly. On the same file, switching
to Preview alone lost the editor offset in the session (3389.5 to zero).
After reading farther in Preview, returning to split showed the start of
the document in both panes. The two mounted regressions lost all 1500
points on detach and returned to section 34 after navigating to 80.

* Keep the last actual clip offset when the current mount detaches.
  A previous mount must never overwrite its successor. Retain the same
  saved offset when the user only changes the layout.
* On an accepted Preview gesture with the editor hidden, retain a source
  location in that tab's text system, bound to its current edit revision.
  Use the existing replacement viewport logic when the editor mounts.
  A content change, new navigation or live scroll supersedes it. No
  selection changes, document scans or new delayed work on wheel events.
* Re-anchor the rendered Markdown block when the width changes between
  split and Preview only, preserving explicit jumps and their echo guards.
  Validate the rendered panes after layout and with a real wheel.

### Interruption and reload

Two review cases started with Preview alone at section 80. An external
replacement appended a line beyond the reading position. An options-only
parse rebuilt the same source. Both returned the editor to section 34.
For the first, carry the hidden viewport into the existing disk snapshot.
For the second, allow an in-flight parse only when the rendered source
and live editor match exactly. Cache that identity by editor and revision.
A new editor or a same-length edit using different bytes cannot reuse it.

A further review found an interaction with shorter files. When the source
location is beyond the new end, discard it and its fragment offset.
Keep the fallback owned by the replacement until layout. A newer input
or different revision cancels it without consuming an unrelated session
offset. Otherwise bound the scroll to the height of the new document.

### Regression record

Run the serial Swift Testing selections in a disposable macOS 26 guest
with the locked Debug app and a test entry point. The mounted cases use
a real editor and the rendered Preview. The editor-only tests drive the
deferred calls directly to control timing. These runs do not measure
keystroke latency.

| Selection | First result | Verification |
|---|---|---|
| Restored split, paged and single-pane openings | All four failed. Restoring the initial layout alone still lost the viewport on a later pane switch. | The four cases passed, then 56 tests across eight suites passed. |
| Leave and return, with and without a Preview gesture | Lost 1,500 points or returned to section 34. Three failed expectations. | All six opening modes passed after preserving the departing mount and the latest gesture. |
| Hidden reload and same-source parse | Two failures at section 34. | Both restored section 80. The eight-mode suite and controls for shrink, equal-length replacement and a different editor passed in a 58-test run. |
| Replace 160 lines with 24, then navigate | Eight assertions failed at `679679f3`. The next two passes returned to 1,000 points, overriding a scroll, reveal, selection or multiple selection. | All 15 navigation cases passed once the fallback retained the reload revision. |
| Same shrink with no newer input | First attempted fix let the old offset exceed the new maximum by 684 points. | Bounding the fallback passed the positive control and 19 editor tests. The broader selection passed 77 tests across ten suites in 29.871 seconds. |

The final two selections cover `EditorTextSystemTests` and
`EditorExternalViewportIntentTests`. The broader one also covers
`SessionViewStateRoundTripTests`, `MathPreviewLiveSourceTests`,
`ScrollSync`, `QueuedHeadingJump` and `PreviewBlockSourceAnchor`.
Independent review identified the missing cases by tracing the call paths.
The failures and passing results above come from execution in the guest.

## Optimized app verification on 23 December 2026 UTC

The private arm64 build combined `784fb797` with the pending editor,
file, startup, language and update changes. Xcode used the committed
dependency pins. This was an ordinary Release executable in an isolated
macOS 26.6.2 guest with French menus. No test launch flag was used.
All 388 files in the transferred app matched the local inventory.

| Identity | SHA |
|---|---|
| Local integration commit | `584b38169df0bd57fb1d9c18df7b230a2d089146` |
| Integration tree | `52a4e995cb06416bc6d8340e67c15e9ec08f3756` |
| MacDown2 tree | `30f8484f17d3e056e33a4fd2ad7f48b057ec3617` |
| Executable | `a8368270061a206f730030072d9fd443f78ff46a7a7c4708d14ab0a67e01c0a7` |
| Bundle file inventory | `0130a1d6e1351cbedb6c50453c46a44dedcfef128684d42e92eaaa085c0d30d9` |
| Transfer archive | `523d26ee54290681ed47c33e5bedd55f75e7cae77aaf961d56b78fe74869730f` |

The [receipt hashes](receipts.sha256) identify the retained local logs
and full-resolution captures. The integration commit was a local test
merge. The source changes are on this branch. These checks do not
qualify a signed candidate or the entire release matrix.

1. The initial 10,366-byte UTF-8 document had 320 lines with CRLF endings.
   A ten-unit selection on line 150 and a 3389.5-point offset survived
   changing to Preview only. A real wheel moved Preview to section 185.
   Returning to split put 185 at the top in both panes and recorded the
   new offset (4208.99). The selection remained at UTF-16 location 4840.
2. Scrolling farther in Preview only and atomically appending a heading
   kept section 233 visible on reload and in both panes on remount.
   After another wheel gesture, an atomic shrink to 62 lines removed
   the old paragraph. The hidden editor clamped to (2013, 0), the exact
   new length in UTF-16. On remount the editor showed lines 40–62 at
   939.5 points. Both panes showed section 41. Restoring the larger
   file kept the clamped selection and viewport. All disk comparisons
   matched the expected bytes.
3. Go to Line, word selection, switching tabs and a normal quit saved
   (4840, 10) at 3432.5 points. Two attempted remote keyboard shortcuts
   entered literal text in this disposable document. The Edit menu undid
   it. The window returned to clean, the disk file was unchanged and
   the app menu quit. On launch both panes showed section 145 and
   line 150. No corrective wheel event was sent.
4. The selected word was replaced with `ownercheck` and selected again.
   An atomic disk replacement produced a conflict. After separate checks
   of the draft, disk and session, only the test app was forcibly stopped.
   The next launch restored the conflict banner, distinct versions,
   selection, offset and both views at the same section. Use Disk
   replaced the selected text, cleared the conflict and retired that
   draft without moving the selection. Returning the disk file to
   its initial bytes kept both views aligned.

| State | SHA-256 |
|---|---|
| Original and final file | `6eee7bd4cd7bf06ed8fb353d2aa244ebd93bf0ae2906be6b49fb1f4db7cdbf60` |
| Longer disk version | `e31a302621601bae409382e0723f0aab07b34732a01dc25e98f1393a1cb62756` |
| Shorter version | `8014b1bee4a9aabc138a5bad196d6888e9754ba6c7f117a40f099f1cf9b910c3` |
| Recovered draft | `0b6434f7d11777b266341ec0a278ed7d01a7d0c22b53505cf8f12c5205a68afa` |
| Normal quit session | `5ec48576de53e4a5fec683b9184393d9f318103459c0b57ae9345c46132350c9` |
| Interrupted session | `e8e720e8a602fe3a4c2faa571253315d4fcc17a93a0532040f87ec4ecd270b46` |

## Reopening Preview Only without showing the editor first

The reader should return to the last section they read in Preview,
even if they quit after a reload without showing the editor again.
The caret may be elsewhere. The earlier design assumed the hidden
editor would remount before session publication. The [normal app and
mounted regression](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-7982085518)
disproved that. A pixel offset alone cannot distinguish two accepted
Preview positions with the same hidden editor. Keep that offset as a
fallback. Do not lay out the hidden editor, change the selection or
encode a line number in the pixel field.

* Add an optional UTF-16 source offset to the existing version-one tab
  record. Publish it only for Markdown read in Preview Only. Only the
  hidden editor's pending source anchor for the current text revision
  qualifies. Never infer a reading position from a caret. Existing
  files without the field keep their behaviour. Older builds will treat
  a record containing this new field as partially readable and protect
  it from overwrite, just as they do other unknown fields. Do not relax
  that rule. Check numeric admission and the actual current line starts
  before using a saved offset.
* Use the same restored document and recovery lifetime as the tab.
  Discard the hint if the clean disk baseline changed while quit.
  Untitled or modified buffers continue to use their existing recovery
  ownership. A hint never selects a recovery record or authorizes an edit.
  Preserve the scroll fallback independently. Reject absent or invalid
  geometry without extra layout, a second parser or a whole-file scan.
* At the first current Markdown frame, allow Preview Only to consume
  the restored source position directly. Keep the editor's pending
  position for a later return to split. A newer scroll, layout, active
  tab, edit, explicit jump or text replacement must win. Split windows
  still read their mounted editor.
* Verify the first visible Preview, later split view, independent
  selection, exact disk bytes, another wheel gesture, changed or
  shortened files and older session admission. Keep the first failed
  restore and the successful same-session controls. Test the ordinary
  app again on a disposable Mac before proposing the state row.

### Keep the recovery format stable

The initial optional session key in `f5aa19cd` fixed both mounted
cases. However, an earlier private build protects unknown session keys
by refusing startup. And an epoch alone identifies a document lifetime,
not the exact current draft. The second review also found that a
position sampled before the recovery wait can trail the latest scroll.
This revision supersedes the optional session key above.

Keep this optional hint with the existing per-installation workspace
view state. Leave the version-one document session and its admission
rules unchanged. A missing, stale, incompatible or malformed reading
hint must be harmless. It may never deny launch, authorize a new file,
choose a recovery payload, change a selection, alter the published
session, or cause a user save to fail. Store only the tab identifier,
document lifetime, source fingerprint already produced by the Markdown
parser and bounded source position. Limit the data size and discard
records for closed tabs. Do not write document content or paths here.

Read the current rendered position after the recovery wait. Include
a validated heading jump and a second switch to Preview Only without
requiring another wheel gesture. An unconsumed or rejected jump must
not change the position. Retain the last hint for an admitted tab
awaiting Welcome dismissal or a current frame. Only publish after a
successful session write. On restore use the existing displayed-frame
and exact-source checks before applying the hint. Require the same
document lifetime and source fingerprint. A newer draft, a replacement
during Welcome or an edit before display can therefore invalidate
the hint even when every line has the same length. No new parse or
source hash should run in the UI callback.

Keep the original mounted test's visible sections and exact selection
checks, exercise all five interleavings, and verify old session bytes,
the presentation-store round trip and the on-disk result after quit.
This UI preference is best effort. As with a scroll update before the
next autosave, interrupting the app may lose the most recent scroll.

### Isolate optional presentation data

The installation snapshot charges the *entire* workspace domain against
its canonical byte budget. A value can be under the reading limit yet
exceed the workspace limit after conversion. Keep the reading data in
a dedicated preferences suite named after the installation workspace
with the suffix `.reading`. Only use it after the normal workspace is
admitted. It does not belong to the captured migration source, the
workspace snapshot or its transaction. If the suite is unavailable,
the next launch uses only the normal editor scroll fallback. Isolated
tests inject isolated stores.

A saved first paragraph also carries information. When the hidden
editor still has a nonzero pixel fallback, quitting Preview at the top
twice must keep that explicit position. Record the accepted first
line without issuing a scroll. The existing rule for a clamped
*visible editor* at line one remains unchanged.
