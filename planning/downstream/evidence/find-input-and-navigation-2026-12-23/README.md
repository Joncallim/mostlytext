# Keyboard Find and wrapped source on 23 December 2026

## What a user should see

Typing immediately after Command-F belongs in Find. Opening Find with a
selection uses that exact source. The editor must expose the result even
if the text wraps differently during a jump. A new selection, text edit
or scroll must win over old movement. Escape and a second Command-F should
return keyboard input to the same document when the dock has focus.

These are private checks on macOS 26. The real application, the mounted
Swift Testing app harness and the optimized package tests are three
different executions. Do not use them as signed or frozen release evidence.

## Starting failures

The [first long jump](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7988668348)
selected line 3,297. Even at the bottom of the scroll bar, lines 2,844
through 2,858 were still on screen. The fixture starts with a JavaScript
fence and CRLF, contains an emoji and 253 repetitions of Markdown with
links, lists and code, then ends with a unique heading and two newlines.
It has 49,418 UTF-8 bytes, 49,416 UTF-16 units and digest
`5acdaba10cc76d6d75aef8390ef432b5a50a83e0e59a612b58c6332cad63bc87`.
See the exact source construction in
[the mounted regression](../../../../MacDown2/Packages/MacDownKit/Tests/EditorCoreTests/EditorLargeScrollGeometryTests+Wrapped.swift).

The [next failure](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-7989401485)
was more serious. In a normal split window on `1e64e243`, Command-F,
a 390 ms delay, Select All and typing `zebra` replaced the open document.
The Find box stayed empty. Undo restored the words. Discarding that
synthetic tab left the original disk file intact. Waiting longer to
confirm focus and then searching exposed a second defect. The first
animated jump stopped around 3,216 and the next stopped at 3,295 even
though the scrollbar could now reach the end.

## How we isolated the failures

| Check | Observation and response |
|---|---|
| Wrapped frame | Both original mounted checks failed. After using live layout as a temporary minimum, 43 tests passed. Reflow exposed two more failures. Preserve the latest source reveal and avoid retaining a stale height after shrink. Three passes of 43 followed. |
| First query | A real field editor test reproduced document replacement. Finding the field by its text worked as a diagnostic. Initial SwiftUI focus alone still failed. A native field tied to the current model took the first keystroke correctly. |
| Selection and composition | New detached and marked input cases found seven failed assertions. The selection seed test found three more. Use the primary UTF-16 range when opening Find and protect the editor, query and sibling fields while composing. A 15-test pass preceded final actor isolation and Replace handling. The 58-test selection then passed three times. |
| Destination moved | The narrow layout alone passed. A font change mid-animation put the first selected character below the clip, at 82,330.4 against 76,916.5 points. A further interrupted selection test found an old scroll at 69,486.5. Guard the exact selection, lifetime, composition and text revision until the settled check. |
| Cancelled animation | Independent review found a cancellation between choosing the clip and starting animation. A first test build lacked actor isolation. The corrected regression showed zero immediate completions and movement to 331,497.5 after refusal. After fixing that boundary, 44 optimized tests passed three times. |
| Release input and navigation | On `554668c6` the original keys searched without editing. Source and Preview both reached the tail, line 1 and the tail again. Return and Shift-Return went to the second and first occurrence of `canary`. Opening a different tab seeded `route` from its selection. Case sensitivity changed the match count as expected. No save or discard was necessary. |
| Dismissal | Left Arrow after Escape did nothing. The first test captured two responder failures before ending without a suite result. A guarded test then captured six assertions across Escape and a second Command-F. An unrelated field retained its focus. Returning control before the dock disappears passed all 25 tests in three suites. |
| Final empty row | The last two labels overlapped. In an isolated measurement build `a47dfe00` a 22.8 point line was followed by a synthesized 14 point line starting at 14. The baseline stride fell to 6.2 points. Returning the caret to the end restored 22.8. The simple three-line control worked at three scales. Changing the font during the mounted Find animation reproduced a 6.4 point stride against 21.6. |
| Reachability | The first spacing correction passed 74 tests. Independent review requested a stronger check. The corrected label was still 4.06 points beyond the scrollable frame. Check the frame at completion without forcing another layout. |

## Pending parser work

[The lifecycle receipt on #19](https://github.com/Joncallim/mostlytext/issues/19#issuecomment-7990675522)
distinguishes the stronger tests from the earlier observation windows.
Three runs of the 58-test Debug controller and lifecycle selection passed.
After independent review, 14 cases joined the original parser task,
including a weak-reference control that released the editor, highlighter
and viewport session before resuming it. All 23 viewport comparisons and
the separate 32-run edited retry matched a clean reference. Both Finder
moves passed again with the task joined. A clean rename followed the
object, while a cross-folder move preserved the edited draft and the
original on-disk bytes.

Keep the first failures. Initial harness attempts lacked two imports or
fixtures and one used an ambiguous FileDocument type. Earlier attempts
compared a subset to the whole document, observed a detached editor,
omitted a binding, or sampled before the two-second shrink delay. These
were separate from the unreachable tail. The mounted retry needed the
same overscroll configuration as the production split editor. Later
runs also checked the alternate overscroll setting. The old lower-edge
lookup returned no viewport at a resolved final fragment. Two Finder
assertions compared `/private/tmp` and `/tmp` after disappearance.
Capture the URL before moving, compare it exactly, and verify the
existing parent, leaf, identity, bytes and recovery separately.

This is evidence for the current lifecycle. The historical offset and
original assertion trigger remain unknown. The normal app checks are
functional observations. No timing here substitutes for the production
edit-to-visible-highlight measurement tracked for 1.0.1.

## The later resize

On `c1a3fa85`, Escape in Find, a second Command-F and Escape in Replace
all returned control to the document. The numbers now had separate rows
but line 3,299 still lost its bottom half, even after using the wheel.

* The private trace `f08f8805` showed a frame of 87,897 points at the
  last animation callback. It then shrank to 87,879.5 with a 453 point
  clip. The label baseline moved from 440.9 to 458.4. Putting the caret
  at the end recovered the height.
* A second private trace `9de47204` captured the actual last paragraph
  starting at 93,323.12 points. The native height changed from 45.6 to
  28 while the adjacent row still required 22.8 per line. The same
  corrected baseline ended 5.22 points outside the clip. The initial
  launch guard refused a reused log name. A distinct log was used for
  this run. Neither diagnostic is included in the application.
* The post-animation test at `278cabdc` replays a same-width reduction
  of that kind. It failed by 5.40 points. A first correction passed all
  74 tests. The reviewer flagged an older resize overwriting a newer
  one if the geometry lookup reentered AppKit. They also requested a
  check before AppKit replaces a previously correct native row.
* In `32f7fbaf` the text view limits a proposed shrink only for a
  current visible empty row on the same measured revision and width.
  It drops superseded requests. It never enlarges a proposed shrink
  beyond the current frame. The normal sync still measures the actual
  content, including after shorter or wider replacements. The targeted
  independent re-review found no remaining blocker.

## Final local checks

| Inputs | Checks |
|---|---|
| `32f7fbafd0f4894149a4cba32ca127d1029dd509` | Optimized package build and 10 height-meter tests passed. In the guest all 74 tests in 13 suites passed three times in 7.547, 6.582 and 6.831 seconds. Each time the last baseline had 11 points of room after the late resize. The binary was verified on entry and exit. |
| `4f57277ac07c401bc9d6d26730d85e909b201d06` | Only the recorded Undo and Redo source locations changed. Both revisions have MacDown2 tree `3a8ec125f0cbc9e6c6e186fdc3513a06f2f32f43`. All 60 Debug Find, navigation, document ownership and workspace tests in seven suites passed in the active guest three times in 36.838, 39.948 and 36.335 seconds. |
| Combined application tree `06171c19d2fc707330cd953cafc6091341c38bef` | Local integration commit `16a0beacf1572af2a5c1e869002a652b29bd1e2a` includes #483 at `eb7d8da4` and #487 at `79b7d20e`. Merging those two heads locally into `4f57277a` produced the identical application tree and the revised inventory matched its new scan. |
| Same combined inputs | Both locked Release builds passed. CLI path, seven document declarations, distribution fields and 746 keys in 16 catalogs across 835 compiled inputs checked successfully. All 388 app entries matched on transfer. The branch and integrated source passed strict lint, format and both compliance modes with zero unverified compliance items. |
| Combined guest harness | The 59 Debug controller and parser lifecycle tests in 12 suites passed three times in 38.754, 38.883 and 36.521 seconds. The controller retry after another edit matched 32 of 32 runs. The earlier integration at `c1a3fa85` also passed this selection. |

In the final Release window I opened the fixture above from another
restored tab. I used Command-F, waited 390 ms, then Select All and
`zebra`. The early image still showed motion. In the settled image the
editor selected five characters at line 3,297 and Preview showed
“Tail zebra”. All three final line numbers were distinct and visible.
Searching for `javascript` reached line 1 and its code block. The return
to `zebra` and scrolling away and back both preserved the last row.
Escape and Left Arrow collapsed the selection. Command-Down put the
caret on line 3,299. Return and Shift-Return on `canary` reached lines
5 and 2. A second Command-F followed by Right Arrow reached column 18.
Escape in Replace and Left Arrow reached column 12 without a replacement.
The other tab opened Find with `route` selected. The fixture matched
its original inode, byte count and hash after quit.

### Identities and scope

- Package lock SHA-256 `d2dd15d953af25c574cd6b322a6d3cc684aeb5f1c29b4a59c8d77f7043c147ec`
- Release package test executable SHA-256 `b94107dbcf324d225cbe906cc3df16c22f762bc97304296886eb835f846c2e33`
- Ordinary Release executable SHA-256 `91a3cb3644acc3d02fa285d0e26ab81d49bd7ada0e39d238cf65ae037a66084d`
- Release transfer zip SHA-256 `47fcac9d695855076d4cb9b4601ecf43503c2a2ff716c822773c4726d0f30fc6`

The test executable was built with
`swift test --force-resolved-versions -c release --filter ContentHeightMeterTests`.
Run the resulting package through the owned helper in the isolated guest
with `--no-parallel --filter` and this expression.

```
EditorLargeScrollGeometryTests|EditorSourceRevealTests|EditorAnimatedJumpTests|EditorScrollAPITests|EditorFrameSyncConfigurationTests|EditorDocumentMetricsTests|EditorExternalViewportIntentTests|EditorGutter|EditorCurrentLine|EditorSecondaryCaret
```

For the mounted tests a private Debug entry point activated AppKit and ran
Swift Testing serially. The Find harness used this selection.

```
DocumentActionOwnershipTests|DocumentEditorFindNavigationTests|FindBarLayoutTests|FolderSearchNavigationTests|LaunchRestoreSettlingTests|QuickOpenStaleOriginTests|WorkspaceIndexFreshnessTests
```

The other harness adds a private outstanding-grammar and mounted file
lifecycle fixture to the existing read boundary. Its filter was

```
MountedFileAndHighlightTests|OutstandingGrammarWindowTests|CloseAfterRetireTests|WatcherBaselineOrderingTests|ExternalFileControllerBindRetryFlowTests|ExternalFileControllerCloseRecoveryTests|ExternalFileControllerMoveRetryTests|ExternalFileControllerRecoveryTests|ExternalSourceFidelityTests|UseDiskVersionRaceTests|WindowCloseRetiredLifetimeTests|WindowControllerEpochCloseTests
```

The [receipt index](receipts.sha256) binds the local build inputs,
harnesses, first failures, repeats, review notes and 138 images. These
are digests of private records. The separate
[language check](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-7991735495)
in the same guest exposed truncated conflict buttons and unusable
placeholder images. Its first run also lacked the comparison licence at
the host path inside the guest. Keep that issue open. The normal Release
app contained no test entry point. Candidate verification and hosted
checks remain separate.

## Keyboard focus and the Format menu · 24 December

A user who opens Find should see Bold turn off before typing. Escape
and a second Command-F should enable it again only if the editor
actually regained focus. A stale menu gives misleading feedback even
when the command itself refuses to change the wrong document.

### First failure

On [05c522e7](https://github.com/Joncallim/mostlytext/commit/05c522e7ed3d2b39bb7466557015b8be38690642)
the [hosted original](https://github.com/Joncallim/mostlytext/actions/runs/51541511190/job/159299995453)
failed EditingAssistsUITests.swift:249 on macOS 26.7.3 with Xcode
26.0.1. The positive control, document, sidebar, return to document
and query existence steps passed. The 21.571 s original check failed
before it could type in Find. Both accessibility snapshots of Bold
still had `enabled = true`. The recording showed a caret in Find.
The [first receipt](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8030117343)
retains the archive digest and scope.

### Ownership and verification

The key window supplies the actual responder. Its coordinator owns
the observation revision that causes the menu to read it again.
A SwiftUI keyboard equivalent can run the command without
DocumentWindow.sendEvent. A field editing notification does not
guarantee notification when an empty query simply gains focus.

Run the production command on a registered, mounted Markdown window
without passing through sendEvent. Require actual editor eligibility
before the transfer. Inspect the responder, revision and command guard
before typing. Check both return routes and unchanged document bytes.
If notification is missing, refresh from the synchronous Find transfer
after the responder changes. Include the fallback that clears editor
focus. Keep query identity, modal, selection, composition and action
guards. Do not add a timer, force a menu open, alter every keystroke,
or change the original test or its time limit. Check the original UI
case again on the proposed revision.

### Reproduction and correction

A mounted regression in [e21d2b0a](https://github.com/Joncallim/mostlytext/commit/e21d2b0af59d430477561321d33e26541f39f4d2)
caught the lost notification without a timer or a synthetic invalid
selection. The registered Markdown window really gave the field editor
focus. Bold refused to act, then became eligible again on dismissal.
The command revision stayed at 2 at both transfers for both Escape
and a second toggle. The first Debug run failed four expectations.
Its log SHA-256 is
`cd3c613dce42fd421ff7e7a0912055ad8cf7bee7414b860d263c6b190e591699`.

[66090c52](https://github.com/Joncallim/mostlytext/commit/66090c52483de10051fbf1a4391c85174d81c432)
compares the actual responder across the synchronous transfer and
refreshes the owning window's command state on change. The correction
also covers relinquishing the editor if the field is not ready. It
does not enable the command on its own. Independent code review found
no further blocking concern in the transfer, editor guards or tests.

On a disposable arm64 macOS 26.6.2 guest the serial, foreground Swift
Testing app host ran the production views and coordinator. It used
the locked packages, a test entry point and the existing command,
Find layout and navigation tests. The new test includes both return
paths, the disabled action and exact editor and file bytes.

| Build | Passed | Duration | Log SHA-256 |
|---|---:|---:|---|
| Debug | 26/26 | 3.907 s | `a888dc69a5485e5e1d0bc40b3bca560af23c88e002c0a69bcd647ad21ed68a07` |
| Release | 26/26 | 3.841 s | `cdba558e93de03a694316e1323e56e6027836527bea18d0edeb34cd595cd3513` |

These checks exercise the focus transfer and command state. The
original automation still has to read the actual menu on the proposed
head. Neither its assertions nor its timeout changed.
