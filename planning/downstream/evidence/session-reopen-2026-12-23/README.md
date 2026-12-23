# Returning to the right place after a reload or quit

On 23 December 2026 we tested a regular Release app and a separate
instrumented test host in a disposable arm64 Mac running 26.6.2. Only
synthetic state was used. The hardware-independent checks below compare
text, focus, layout and lifetime. These runs do not qualify the signed
candidate, the historical UI runner timeout, cold-launch latency or
the 1.0.1 input-to-paint target.

## What broke

[Initial 18-tab failure](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-7999467700)
and [two-tab reproduction](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8000609484).
Use [the ruler document](../document-save-2026-12-23/reflow.md)
with 203 source lines, mixed LF and CRLF, 1,773 bytes and SHA-256
`7753de472b46f4bfd49ecb3addbb98cf5f9e0ee51dfdd613c64f50547b22618c`.
Saving while reading lines 187–203 and relaunching showed lines 148–170
with the insertion still at 203. The editor could therefore agree with
Preview and still be on the wrong paragraph.

| Exercise | First result | Repair and check |
| --- | --- | --- |
| Restore a grouped split, Editor Only and a middle position | Nine failed expectations on the initial control. The top UTF-16 position went from 1449 to 1117 at the end and from 702 to 665 in the middle. Reapplying the pixel value still failed. | A source fragment restored the reader's place. Requiring both the original absolute Y and the original source after reflow was inconsistent. The source test in `9f5b5d9c` failed seven expectations before `dd3c8da7` and passed after. It checks the fragment, displacement within a point or the measured bottom clamp, selection, bytes and next publication. |
| Layout, composition and later input | The first empty-clip fixture retiled. With the empty read controlled, `5070e297` had 13 failed expectations, including a provisional IME caret, a delayed scroll and stale Preview. | `a0ee6d21` passed all 15 methods and a separate 25-method session selection. See the [measured split](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8001770788). |
| Keyboard focus on launch | With tab 1 selected the key sequence was 0, 1, 2, 3, 1. First and last selection failed too. The pinned flag was lost in six checks. | Show the selected tab once. The three sequences became [1], [0] and [3]. Preserve pinned records before and after visiting a sibling. |
| Hidden documents | The eager build failed 28 checks for presentation of inactive tabs. After deferral the selected sibling gained a second sidebar action. | Keep file owners and watchers alive. Mount only when visible, key or main. Switch using the native group, replace the selected character via a key event and undo. Also close an unseen document and show another without taking focus. |
| Detach | The first test expected the previous key window to remain key after ordering the detached window in front. | Removing the tab preserved the previous key. Ordering it in front made it key on both four plain AppKit windows and the product. The separate non-key control still requires the prior key window. |
| Deep pixel fallback | 12,000 repetitions of `Row 1 🐈\r\n`, no position hint, selection at 4 with length 1. At y = 100,000 the unchanged and replaced hidden cases lost 50,369 and 50,340 points. The active case lost 50,370. | Defer clamping past the 50,000-point temporary editor height. Check the measured scrollable range exceeds 100,000, then require a result within one point. Check selection and disk bytes. |
| Writes and pane changes during attachment | A queued watcher test passed. Synchronous delivery of the same kind of snapshot reproduced y = 0. The controlled run had eight failures including a newer mount being detached. A burst of three revisions still lost the position after a single write passed. | Compare true watcher delivery while hidden to controlled reconciliation with real atomic snapshots before yielding. Preserve a valid request while the document is current. A return to the top between writes wins. |
| A formatter moves a paragraph | Adding a prefix or ending the file exactly at offset 400 preserved an invalid anchor. Switching panes lost the fallback in both cases. Six expectations failed at `45484429`. | Check that the new line index still has a paragraph start. Otherwise retain 250 points and verify the next mount. Both cases and the navigation control passed with `cb69f839`. |

A saved pixel value without source information cannot identify the exact
paragraph after reflow. That case uses the measured scrollable range.
New positions require the matching tab, recovery epoch, content digest,
selection and scroll record. An old or inconsistent hint cannot open a
file or replace the workspace's session record.

## Ordinary app

The first successful source-position run used MacDown2 tree
`f037bcae49e1f83488598345f54d48c3eec4a0be`. Show the end, quit and reopen.
Scroll to line 115 with the caret left at 203. Quit and reopen a second
time. Both the end fragment (1449) and the separate fragment (842)
survived. All 388 bundle files, executable and preceding session hash
were checked at launch. The private manifest hashes for that run and
for its follow-up selection controls are
`97f1fa6c3a3fcd4b794cb0b860828d5142b68cb90bfc974053f01a654cfcdaab`
and `f55c01213d6221ddfaf63fed62db38f4e37dcdee636d1590b217f522a72c6d60`.

The launch profiles recorded stacks at 5 ms intervals for 9 seconds. There were 675 main-thread
samples under restoration with all views built and 127 with the
inactive views deferred. This locates work. Startup alignment,
virtualization and other load preclude a latency conclusion.
The plain AppKit and ordinary Release comparisons each used the same
documents or window count as their respective failure.

## Window size and tab selection

A saved 720-point width loaded, but dragging the window wider and
quitting restored 720 again. Constructing the selected controller
first did not fix it. An end-of-resize handler that required an
existing frame owner also failed. A private trace then saw a real
720 → 862 → 859 drag and zero of the 18 windows holding the AppKit
autosave name. The installed AppKit header for `NSWindowController`
documents that assigning the controller's window also assigns its
autosave name. The registration moved after that assignment.

With that change, 723 points persisted on the initial window but a
manual resize to 827 points on another tab reverted to 723. The last
change lets the active sibling save the group's frame when a live
resize ends. This only applies if the group owns that name. Isolated
tests continue to exclude AppKit frame preferences.

In the final private comparison, the first tab in use was Map.md.
A drag from 723 to 827 points survived quit and reopen. Switching to
Maple.md, dragging to 734 points and quitting without going back also
preserved the width and the seven-character selection on relaunch.
The sidebar had one control that both hid and restored it. Typing x in
a newly selected tab put the character at line 4, column 1 and moved
the caret to column 2. Undo restored the 35-byte text and the saved file
kept its inode and SHA-256. The dirty dot remained after Undo. The file was not saved again. A display
driver rejected a named bracket key before sending it. Four Control-Tab
switches then reached the ruler at line 115, caret 203. That position,
source fragment 842, selection 1773:0 and width 734 survived a further
quit and relaunch.

This comparison used one additional build of the combined tree with
the pending update and language changes from #483 and #487. The
archive was a private transfer between build and test machines.
No binary or feed was published.

```
Local merge 44bcc882a3d7f8a9278d589067a470ba2ff56194
Tree 8bb151f39d41773c745822588d2bf2b0aeb56c2f
MacDown2 subtree c06b1b68d2e11d86a9443ffeca1f129009478793
Transfer archive fb4d938fc617c059c25696008f2ea53589f314c0a6de6e7c058e77f7b5d03086
Files list 81cb683327b4fc0a014e03f1a8480f86fee8e87f4bf730b2e0357fff7cbaa1d5
Executable e571bfc98256e3197423404f28d0280c8a7f04587ae34c14c293d3df39c99b98
```

## Checks and limits

For the editor and file changes the tested source is
`1f17602d9b70dd89ca1778e3a73c047505bc473f`. Integrating the latest #490
head in `3896c957e6a883d3c8eec171665b69ca70636f91` changed documentation
only. Both have MacDown2 tree `2b0b7ad020e54e74e5a9da24f956c5ea4b3a4cb9`.
The earlier pane and session checks at `cb69f839` precede the sibling
resize handler. The regular Release app exercised real drags. The compile-time
`UITEST_ISOLATED` path continues to exclude frame writes.

Use the pinned Xcode project and run the selected MacDown2Tests serially
on a protected macOS 26 desktop. For the engineering comparisons here,
the guest instead ran the same Swift Testing methods in a Debug host.
It selected the real app module with a guarded test entry point, verified
the executable and session hashes, required an active application, and
ran one selection at a time with `--no-parallel`. This uses real AppKit
and WebKit windows. The ordinary app checks above use a separate,
unaltered application entry point. Neither replaces hosted Xcode or a
signed install.

| Selection | Observed result |
| --- | --- |
| EditorSourceRevealTests | 14 passed, 2.867 s |
| SessionViewStateRoundTripTests | 28 passed, 87.348 s |
| EditorViewRealMountTests, EditorCompositionHostTests and DocumentWindowSettingsTests | 24 passed, 15.965 s |
| File state, composition, rebind, retry, moves, recovery, baseline ordering, notice, close and Use Disk | 61 passed in 12 suites, 13.110 s |
| ExternalFileWindowOccupancyTests and ExternalFileControllerLiveLatencyTests | 3 passed, 75.594 s |
| Grouping, frame settings and source reveal again at `1f17602d` | 19 passed in 3 suites, 16.155 s |
| Optimized WorkspaceTests selection | 327 passed in 53 suites, 35.274 s |
| Optimized EditorCoreTests, HighlightingTests and ThemesTests | 1,308 passed and 15 skipped in 184 suites, 261.127 s |

The rows overlap. Do not add them together. The package build used
`swift build --build-tests -c release -Xswiftc -enable-testing --force-resolved-versions`
with the committed lock. The guest used the project’s helper with Swift
Testing and serial filters. The broad editor run excluded the separate
HighlightPerformanceTests and EditorHundredCaretPerformanceTests.
It did not retime the 1.0.1 goal.

The occupancy test measured the whole test process with three real
windows, three parent watches and three file watches. Over 20 bins the
bound, unbound and rebound phases recorded 27, 22 and 21 interrupt
wakeups. The separate external replacement caused 11. The closed
control recorded five. Other activity in the process can wake it.
Do not attribute the entire count to file monitors.

| Atomic write | Actual debounce | Debounce end to model and editor | Rename start to both |
| --- | ---: | ---: | ---: |
| 1,000,000 bytes | 152.40 ms | 126.28 ms | 278.92 ms |
| 10,000,000 bytes | 163.16 ms | 1,034.79 ms | 1,434.69 ms |

These are observations on the guest. The last column includes event
delivery and validation. It is not a debounce setting or a new budget.

The plain string scan first failed because two existing localized
`Untitled` fallbacks had moved. Review confirmed that both routes
still use the same localized text. After updating the reviewed positions
and digest, all 61 selected routes passed. The independent literal guard
found its one reviewed exception. Catalog checks passed, including the
compiled Release app with 746 distinct keys and zero missing routes.
Strict SwiftLint 0.65.1, SwiftFormat 0.63.1, the localization checker
tests, the committed package pins, both compliance modes and
`git diff --check` passed. The full integrated workflow and final
candidate remain separate checks.

An independent static review identified the first empty clip, input
and composition races, frame and deep-scroll risks, and the interrupted
handoffs. Controlled tests, an ordinary app comparison and targeted
re-review covered the fixes. The reviewer did not run the guest.
Keep the original failure records, the dirty-indicator observation
and the formal #12 acceptance matrix visible. No signed or public
release decision follows from these engineering comparisons.


## Receipt inventory

[SHA-256 checksums](receipts.sha256) identify the guest logs and both
launch profiles. The local `session-c06b1b68` bundle also preserves 30
screenshots. Its `SHA256SUMS` digest is
`f9a529d0e69b26d9ad6de05a395df5749cb322ad09e4ea0a13f78f1f512f4f69`.
The logs and images stay private.
