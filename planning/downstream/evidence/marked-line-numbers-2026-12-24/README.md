# Keep line numbers aligned while composing text

## Owner summary

An accent in progress on line one can make the blank line below it
say 3. TextKit, the system that draws the text, already shows the
provisional character. The line numbers still use positions from the
saved editor model. Keep that model stable and let the ruler and its
current-line background read the provisional positions together.
This change must preserve ordinary typing, selection, undo, recovery,
scroll position and the cost of showing a small part of a large file.
It changes no action, wording, file format or input method.

## Evidence and ownership

[Observed twice on 4137b5fd](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8027676161)
in the split editor with Outline visible. On the first line of the
1 MiB release fixture, press Option-E after the heading marker and
hold the accent. The blank second line receives the third number.
The next paragraph has none. This also happens after the document
settles. Committing the accent and saving wrote the expected bytes.

Work from `05c522e7` in [#491](https://github.com/Joncallim/mostlytext/pull/491)
to include its existing undo and final-row repairs. This is a narrow
correction to [E22 §6.1 and §6.6](../../../epic-22-implementation.md).
Preserve the [test evidence rules](../../../RELEASE_HARDENING.md).
No new package, dependency or storage owner is needed.

## Contract

The document line index maps UTF-16 positions to logical source lines.
AppKit's marked text changes storage without publishing each intermediate
edit. The visible fragments then belong to another coordinate space. A
one-unit insertion moves line two to the old start of line three if
line two is empty. A fragment at the new start of the paragraph fails
the ruler's exact-start check. Suppressing drawing or making wrapped
fragments into lines would leave the positions wrong.

* Keep the existing index for committed commands, publication and
  history. Limit a transient projection to the text system that owns
  the mark. Use actual storage positions, including a replaced selection
  and subsequent changes in length. Invalidate a previous projection on
  document replacement. Do not retain a string or layout fragment.
* Reuse the unchanged prefix and suffix. Count only the affected line
  boundaries, inspecting the neighbours so joining or splitting CRLF
  is correct. Use the same LF, CRLF and CR rules as the document.
  Neither the covered selection's old bytes nor all following line
  starts need to be copied. An unusual disjoint update must include
  all changed positions. No guessed offset may index live storage.
* Use the presented lines for label positions, digit width, the active
  line, the current-line background and the final empty visual row.
  Keep the real first-row baselines and visible-only layout. Use the
  live selection during a mark and the original primary selection rule
  outside it. Repaint on changes to marked input even when the caret
  stays put. Do not publish intermediate text to trigger a repaint.
* On completion or cancellation use the ordinary document path. Guard
  a replacement during an input callback. The existing AppKit undo
  grouping, model synchronization and committed reload rules remain
  authoritative. A different tab cannot inherit the mark.

## Evidence required

First compare actual drawn numbers with and without the one-unit
accent in a mounted editor on the unmodified product. Preserve the
failure. Compare incremental positions against a freshly indexed live
string, including line endings, equal-length replacements, emoji,
multiline changes, final empty rows, explicit replacements, ending
input and storage replacement. Check that marked input does not
publish a document edit. Verify the existing draw, composition,
current-line, selection, undo and large-document suites. Repeat the
original sequence in the ordinary isolated app. Keep performance
measurements separate from visible colour timing and final
signed-application acceptance.

## Results on 24 December 2026

### What changed

The ruler draws provisional positions only while the editor has
marked text. Commands still use the committed index. A small list of
line starts replaces the part affected by the mark, including its
two line-ending seams. The old prefix and shifted suffix are looked
up by position. A temporary listener on this editor's storage reads
character edits before paragraph formatting can widen the range. It
is removed as soon as the native input operation returns. A replaced
text system cannot receive that result.

The usual single reported edit still takes the checked incremental
path. If the final range cannot explain an earlier provisional change,
rebuild the committed index and tell Find that the complete range
history is unavailable. This rare path may read the whole document.
It avoids applying an incorrect patch to an older set of line starts.
A disjoint provisional replacement can also enlarge the interval
between the outermost changed positions.

### Failing controls and repairs

* At `1ae7732e`, representing the unchanged editor at `05c522e7`,
  the bitmap of the second row differed only while the accent was
  held. One of two mounted controls failed. At `b485cb48`, the
  original control passed along with 42 related cases in eight suites.
* Independent code review asked for direct commit after disjoint marks
  and for the actual number of units scanned in a long line. At
  `48e38dde`, the committed second line started at 4 instead of 3.
  A separate test expected line three at the start of line two. The
  corrected test uses the original length and a 32 KiB heading.
* At `67a08f14`, disjoint commit, Undo and Redo passed. One of 218
  tests still failed. The observed character span for a single accent
  was 32,773 UTF-16 units after attribute fixing. Moving observation
  before that step passed the same limit of fewer than 64 units.
* At `d82fefdb`, 218/218 passed across 27 suites in 12.979 s.
  All 1,012 EditorCore tests passed across 114 suites in 41.742 s,
  including the gutter/status synthetic loop and the 1 MB mounted
  100-caret insert (8.841167 ms). These selections overlap. Neither
  timing measures end-to-end highlight paint. The focused independent
  re-review covered ownership, undos, bounds, CRLF, label width,
  redraw, Find and the two failures. No further P0–P2 was found
  within that scope.

### How to repeat

In MacDownKit, build with the committed dependency lock using
`swift build -c release --build-tests -Xswiftc -enable-testing -j 6 --force-resolved-versions`.
Run the Swift Testing bundle serially with filters
`EditorMarkedLineTests|EditorPresentedLinesTests|EditorGutterViewDrawPathTests`
and `EditorCoreTests`. The local runs used the SwiftPM testing
helper in a disposable arm64 macOS 26.6.2 guest, build 25G83, with
all 136 files verified before the final selection. Package tree
`6bfb4089d456b372734c245cef9059f138a1a9dc`. Test executable SHA-256
`21074a4a514e038e17b44dac1c244411213580edd5591be78b252f557fb524f3`.
The initial Release build omitted enable-testing and could not
import TextSearch for testing. A subsequent compiler diagnostic
caught an unsafe notification capture. Both were resolved before
running the corresponding tests.

| Revision | Serial guest log | SHA-256 |
|---|---|---|
| 1ae7732e | red121b-accent | `5f1a7087d8e24a377afd8eec19de0b478b6112eb6d836610559759341768e7f0` |
| b485cb48 | live121-first | `7520e537eda6fe96a151e7f445aadae28d10bc8b3b32c04166594087a5190d70` |
| 48e38dde | distant121-first | `94277c6a0f4071e229968222b9ef6b446d5789f25de71dc6a00fcc883db9768c` |
| 67a08f14 | commit121a-first | `0ed81f05d7b904474a9fcc31bf35190baa2c082dcd750d843945226477336f81` |
| d82fefdb | will121-first | `88b75f34dde11802a4222e831c262ba1652a49c19f429e9d0e9a01422887e6a4` |
| d82fefdb | will121-editor | `8bd92818217f627945ec02e9037f3fdd8ec58f17c70329116d235981299b7b1e` |
| d82fefdb | dbg125-editing | `5e0da4cd7c60f110ec23efbad9ee465810ecac066be772eec3f67549daa3ee69` |
| 1437d974 | rel126-lifecycle | `fd921004460c1ee80e2e70a9f8e3dcce89739f669bd912afa1cc569a62f5025b` |
| 1437d974 | dbg126-glyph | `216d22921fd60299739b88ffac76d0aeedc74c35a10398e51c3d12cf05da0812` |
| f23ea857 | dbg127-orientation | `93680ea4bbe417b09de7edbb7d0890abe448f3c75add42512e2087a639d34f0d` |
| f23ea857 | rel127-orientation | `6ecae687c2cdaa123d12e190eac936fa5368e5af569ba6a756e37dcd3aaf087d` |
| f23ea857 | dbg127-composition | `fe4fab02ddfa41db7dfbf9a7d9723f86549ef46e834d7f5965eeb5bcaae6c7c4` |
| f23ea857 | rel127-composition | `cda1e71e9c042d6d75cbdfba334707afa0ef3ae5410b8e59a86d10a919cfd4fd` |

### Wider checks

Debug EditorCore and Highlighting ran serially in 485.457 s. Of the
1,206 reported tests, 1,190 ran and passed. Sixteen opt-in tests were
skipped. The two Release lifecycle tests then passed in 14.366 s
with `MACDOWN_VIEWPORT_LIFECYCLE_DISPLAY=1` and
`MACDOWN_VIEWPORT_LIFECYCLE_ORACLE=1`. The independent full parse
agreed after motion, history and composition. The display test used
1,049,851 UTF-8 bytes and 1,049,848 UTF-16 units, one more of each
after Redo. These are request-to-result times in ms from one VM run.

| Action | Matching visible paint | Bitmap readback |
|---|---:|---:|
| Move to end | 263.012 | 265.444 |
| Move to top | 73.093 | 74.152 |
| Undo | 14.669 | 15.239 |
| Redo | 18.550 | 19.426 |

The first two jumps exceeded 50 ms. This is a correctness check.
The separate 1.0.1 input-to-highlight target remains open.

A test-only change at `1437d974` still selected three passing tests
in two suites for the single orientation probe. Swift Testing also
matched the source filename. The probe needs exactly one test to
attribute a deliberate glyph failure. Moving the other cases to
EditorPresentedLinesTests.swift preserved that contract. Both Debug
and Release at `f23ea857` selected and passed exactly one original
orientation test and, separately, all nine composition tests across
three suites with
`EditorPresentedLinesTests|EditorMarkedLineTests|EditorMarkedGutterDrawingTests`.
The production code in all three revisions is identical.

### Combined editor package

The combined editor, recovery and Find branches have the same package
tree as `f23ea857` (`c60f3c91b3d8e6acf8dd2a7d2a3816637025ded6`).
The optimized Release host verified all 136 input files before and
after running the EditorCoreTests and HighlightingTests selections
once, serially. Of 1,206 tests reported in 171 suites, 1,191 ran and
passed in 288.901 s. Fifteen opt-in tests were skipped. This includes
no new result for the historical parser trigger. The 1 MB mounted
100-caret edit took 10.798 ms. The 8 ms gutter and status loop passed.
Neither measures when highlighting becomes visible.

Package archive SHA-256
`a56b53860b2567438e63c1606f14fd4968cd534bb4e40541c118a8a365e6b892`.
Log SHA-256
`28727b3eed38b93335ee58b91d778847026ce0a3eac43a2f80448247a2a8ca80`.

The same package tree in Debug on the disposable macOS 26.6.2 guest
also matched all 136 files before and after the serial run. Use the
SwiftPM testing helper with `--testing-library swift-testing --no-parallel
--filter 'EditorCoreTests|HighlightingTests'` on the MacDownKit test
bundle. Of 1,206 tests in 171 suites, 1,190 ran and passed, 16 opt-in
checks were skipped and there were zero issues in 457.895 s.

Debug package archive SHA-256
`ac7d29e8f06023af5cc30e8f7a07ee08879f289742398036fb5e348793a1cd4c`.
Log SHA-256
`4885b5d637eced5dafc82b59f504ca9164f83dcc2e2ec9f5acc475b2228e1f74`.

## Held accents in the ordinary app

Use the [same Release build and guest](../redo-recovery-2026-12-24/README.md#normal-release-application)
as the session checks. Open the 1 MiB numbered Markdown fixture
with the editor, Outline and Preview all showing. It has 12,480
numbered sections followed by a final heading, 1,048,576 UTF-8
bytes and 1,048,576 UTF-16 units.

1. Go to the start of the first heading and move past `## `.
   Hold Option-E as a dead key. With the provisional accent visible
   the first row remained active and the empty second line retained
   its number. The following paragraph began on row 3. This held
   both on the first frame and over ten seconds later. The disk
   hash stayed unchanged.
2. Finish the accent with E and save. The heading began with
   `éSection` in the editor, Outline and Preview. The file gained
   two UTF-8 bytes and one UTF-16 unit. Session range (4, 0).
3. Undo and Save returned the file to its original hash. Start
   the mark again, inspect the three rows and cancel with Backspace.
   The saved hash was still the original. Session range (3, 0).
   No provisional text was written as a recovery draft.

During the marked interval the status bar displayed its unavailable
position indicator (—). Its normal column and selection calculation
uses committed counts. The active-row marker and line numbers stayed
visible. After commit the status read line 1, column 5. After cancel
it read line 1, column 4. This case does not assert an intermediate
column for text still being composed.

The first collection script expected a recovery directory even on
a fresh, clean open. It stopped after taking the frame and reading
the disk and session. The next capture checked for an absent directory
without disturbing the mark. After cancellation only a recovery
ledger was present. This covers the keyboard path on this layout.
Other input sources and final candidate testing remain separate.

| File or text receipt | SHA-256 |
|---|---|
| Original, undo and cancel | `ab324bbbd9e042518abac16949cd8258ef3b6ca3b33c1fc2aeea057935216173` |
| Committed accent | `bc4a1fab1e8de2f0fea56c6a2ca7467b5583b6bbc3ff693dc393fbc13ed78eba` |
| First interrupted capture | `630bc5abac093209180db6e96db1a3a7fc9ce4bf68e1da94bf4bb29ea9095437` |
| Still marked | `93390d711cc44a09cfd35b832a6aced5a2250336aca679ba7faa39a1323daada` |
| Committed and saved | `6a13db364685de4e9985d5a9925605ad6470d396eaae29c85854a7863c86eca5` |
| Undo and Save | `fa5aeb74317badb60acca7c0bec3322cdc79440d8905aa06bb5577932cf76786` |
| Repeated mark | `a59dab89a02f545f25c23b95af5a04383598cdbb64d109f0b717fe5c3ecd0022` |
| Cancel and Save | `b70e1e97f86a6b55070fbf3838f3701fc23fed58fb7231f7e75d9a450ed0b294` |

### Entering an accent while Preview catches up

In the same ordinary app, enter A in lower case after the opening
`## ` and start the accent 42.4 ms later. That interval measures
dispatch by the guest controls. Frame 4 of 26 showed the provisional
accent after the letter, the first three row numbers and the first
row active. Preview was busy and still had the old heading. Frame 7
showed the new heading beginning with `aSection`. After settling,
the draft held 1,048,577 bytes at offset 4. Its hash matched a
separately computed insertion of the letter alone. Disk still
matched the original.

After Backspace cancelled the mark, one Undo and Save did **not**
return the file to its original hash. It matched the draft with
the letter. A second Undo and Save returned it byte for byte.
Keep the first result separate pending investigation of undo grouping.

An initial wheel gesture at the top did not move the viewport.
After deleting and replacing the space and saving, 24 wheel events
in the other direction put the paragraph for section 00002 at the
top of both panes. The delayed frame agreed. The session reported
scroll offset 240 and disk still matched the original after quit.

| Observation | SHA-256 |
|---|---|
| Input and frames log | `15021978a56a9430a534e13dbd7271852eb28dd197128bee8996e48b38f617d8` |
| Committed draft only | `fdfa8b0df75215fdaaff988cbd9720aebfc98becf03a377935f8d86f5066bffe` |
| Held mark | `e46ddeb94d16baa6a50929b1ec84ff959015308b623f9d409bb1c079d64ad7e2` |
| First Undo and Save | `1d33e1dd2b9ae77f78e10c144fb97d8bace842cab4ad4db79dc7db2887ce14e4` |
| Second Undo and Save | `eac102aa5d29da11579f4e1b4db7a61148035b9c99f2a2253945cc61a018566b` |
| Wheel at top | `47b5ba5ba0182b8c7d8b24d4483686709ef1cabed47f56e25c5b2b42065bc4ec` |
| Second wheel control | `7b73e466bd56fa8c63931f86a9e73f02b349b49c38836bde2775347f56fab568` |
| Scroll down | `6e4b43e4cb12f55b4ae3475c88bf3e0add8849fff83c550af00b4d4e7f2a0e00` |
| Delayed comparison | `45eb77e5d5a94e9ee0e9b653e70cbaf01c9a86ddecef0f131cd4ebaa2ea8c76b` |

## Amendment for the first Undo after cancelling an accent

Typing a letter and cancelling an uncommitted accent should leave
the letter available to Undo. The first Undo in the ordinary editor
above left it in place. Keep both observations.

### Compare against the same guest

Use the same 1 MiB Markdown file, keyboard layout and UTF-16 position
3. An isolated AppKit control with an ordinary editable NSTextView,
the TextKit 2 storage, layout manager and container, and Undo enabled
received the same keyboard sequence. The control read the fixture
once. It recorded byte counts, SHA-256, selection, marked state and
Undo availability. Its Save command only recorded the current text.

* The gap between dispatching the letter and Option-E was 48.0 ms.
  During composition the text had 1,048,579 bytes. Backspace left
  1,048,577 bytes at offset 4. One Undo returned 1,048,576 bytes
  at offset 3 with the original hash. Redo returned the letter
  alone. Undo restored the original again.
* A second control logged the text input callbacks, lengths and ranges.
  It received the same sequence with a 68.2 ms dispatch gap. The
  mark began at (4, 1). For Backspace, AppKit inserted one character
  over that mark, then sent `deleteBackward:` with no mark. The
  deletion returned the cursor to 4. The same first Undo worked.
  The first launch check for this control ran before transfer had
  completed. No application started until the archive verified.

| Receipt | SHA-256 |
|---|---|
| Standard control source | `5f4c402f7e9afe965c84ac7475de1a826afe7011eb0656dcd6c1f21061f1b3b2` |
| Standard control executable | `f4b17ffd4161e26010a699749b65dafdd22a9fa87bbab1782cdc9bb3fe354945` |
| Control action log | `a8236cc65924d416b3e78f82b93ac4bb4d676627beeb0be3f1248e9203dd330c` |
| Observer control source | `0a122b1209a990549c96644614609cced00b3df3d6f5ef28a615251f29a54aa7` |
| Observer executable | `d829765eef498c531640268791ac464188f2cb813bf356a92c73d7c1e5aab87d` |
| Callback log | `7fb8e0a14aa4bb169052f445ba0795a4fec84a5706c01f2f91259505e5ab4687` |

### Ownership and proof

One AppKit callback need not equal one keyboard action. The private
marked insertion manager already keeps provisional text away from the
tab's Undo history. If it ends the edit at that intermediate insert,
a cancellation can leave two offsetting edits in one public Undo step.
Exercise this hypothesis in a mounted editor before changing it.

Keep the transaction in EditorCore. For a plain Backspace within a
provisional insertion, let the input method finish processing the key
before deciding what belongs to the tab's history. Preserve real text
changes, including replacements outside the mark. Keep selection
replacement, explicit commits, multiple carets, document replacement,
reentrant callbacks and modified keys distinct. Never infer completion
from a timeout. Avoid a document copy or full comparison for the common
case. Preserve the typed bytes, UTF-16 selection, line index, published
text, deferred reload and the order of Undo and Redo.

Verify the original ordinary app path after the change. Check that
committing a real accent still produces a separate edit, and that
Backspace after a completed edit still works. Keep the keyboard
control distinct from a full CJK input-method acceptance run.
No change to the highlighting budget or any release policy.

### Event boundary in the mounted editor

At 7b4eb8e0, setting the marked text in the mounted editor and then
delivering a real Backspace key event left the accent at offset 5 after
Undo. In the ordinary keyboard run the first Undo left the typed letter.
These are different intermediate states. Both missed the expected
return to the original text in one step. Four of the 19 failed checks
in this Debug run concerned the editor. The other 15 concerned recovery.

The change in 7e884af1 waits until the input method finishes processing
that Backspace event before releasing the provisional Undo manager.
The focused package rerun passed 50 tests in seven suites in 77.321 s.
A second run at 651ab9f5 passed 41 tests in five suites including external
replacement during Backspace and the Markdown delimiter controls.
These totals include recovery tests and overlap.

| Debug receipt | SHA-256 |
|---|---|
| First test archive | `e249ebea2a6155692747019794463e850da38cb8e4f084b01ee27925cc5b278c` |
| First run, 10 tests in 3.146 s | `586d10a9a99cfaae04c944b3ec0d36af8d4dedc90855f33b56bfdda39ae1c888` |
| 50-test run | `4d143658bede0f63682671faf6e71514fe80e975fc55de76e571f8da6c48d3ef` |
| 41-test run | `517966e23201bd5c8db8699da003a0f7f1eb65390dd0dd43504512fe59c49892` |
