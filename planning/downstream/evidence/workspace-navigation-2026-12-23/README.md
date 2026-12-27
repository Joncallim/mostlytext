# Opening a file from a changing folder

On 23 December 2026, an isolated macOS 26 guest ran the ordinary Release app, a separate Debug test app and selected optimized package tests. All documents and folders here are disposable fixtures. See [the original failure on #17](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-7984706045) and [the first repair and further failure](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-7985498322).

## F18 and F19 · keeping the list and the choice current

1. In the first Release app, type `leaf` in Quick Open, then rename `Sub/Leaf.md` to `Sub/Maple.md` outside the app. The old row was still present ten seconds later. Return safely refused to open it. Add `Sub/LeafNew.md` with the panel open. The sidebar counted the addition within three seconds. The panel still had no match after 24 seconds. The field ignored typing after refusal until clicked again.
2. With `map` in the field, create a better match at `Map.md`. The stale row still appeared by itself. Clicking it highlighted a different result and again lost keyboard input. Neither stale action opened a different file.
3. On the repaired panel, add and remove a better match without typing. The highlight followed `Sub/Maple.md` as its rank changed. Remove the chosen file. Return did nothing. Empty the list, then add a different match. Return still did nothing until an explicit choice. Down and Return opened the chosen file. In a separate stale-click check, typing the next letter worked without refocusing. One unsupported remote Backspace command was never sent. The subsequent check selected the query and typed it again.
4. Add `TrustNew.md` under the target of `Jump`, a directory link to a sibling of the workspace. Without a query change, the result appeared under `Jump`. Opening it retained the lexical URL through the link. The system directory chooser resolved the original alias to `AAGrove`. The alias-root case is covered separately in mounted tests.

The first panel change preserved a file across a reorder, but review found that a refresh through an empty list could arm a different row. Both assertions failed in the empty-list control before `1468e525`. A missing choice now stays empty until a user selects a row or changes the query. A click carries the displayed query and result identity. The panel listens to completed index publications for its own window. There is no second folder-index watcher.

## F19 · nested selection, cancellation and stale listings

The app opened the correct document, but the parent stayed collapsed. Expanding it by hand left no selection. All four mounted combinations of new or existing tab and ordinary or linked subfolder failed at `bb46b20d` with the new regression. The destination tree had no visible row for the selected URL.

The corrected open path loads the missing ancestors in the destination tree. The controller rechecks document, caller, folder and window identity. The tree distinguishes a filtered or unavailable entry from an obsolete request. A filtered document may still open. An obsolete request may not reclaim the window, select a row or start a watcher. The path walk is bounded by the number of components below the root. A separate Foundation control limited to six steps showed the prior URL-equality loop could revisit the filesystem root if the workspace URL lacked a trailing slash. That control was not a measured app hang.

| Control | First failure | Corrected result |
| --- | --- | --- |
| Authority already expired | `bb46b20d` exposed a child and added a watcher | No read or extra watcher |
| Choose another row and clear it during an intermediate read | The older request continued to the target | No late selection, expansion or watcher |
| Expire authorization while a read is held, with and without a newer expansion | Initial code could publish a listing after losing authority | Only the newer user expansion may publish it |
| Expand an empty directory, collapse it, then create a file | `98d4d2e6` reused the empty listing. Even a subsequent rescan left no selection | The new file is selected on first reveal and after rescan. A filtered sibling remains hidden |
| Collapse the parent while a child is loading | `8bc5cf9a` left a hidden child expanded and watched | Only the root remains watched |
| Rename a selected row before a watcher refresh | `b9966897` cleared the old row and cancelled the new selection. Both checks failed in the control at `6944f010` | The stale selection and rename are cleared, and the replacement path is selected. Explicit user changes still take precedence |

## F21 · Recent Files

With the menu open, move A to `Received21/Amber.md` and put distinct B at A's former path. Choosing the stale menu item offered the system Open panel. Cancelling opened neither file. Open A explicitly, close it and move it again to `Files14/Relocated.md` while the previous name is on the menu, this time leaving that name vacant. The menu followed A. Its editor, Preview, inode and session URL matched. A and B kept their original hashes. These are control results on the original Release build. No change to recent-document storage or bookmark authority is included here.

## Final ordinary Release pass

- Open `Sub/Maple.md` and `Jump/TrustNew.md` from Quick Open while both documents are open. Close each and repeat from a different document. All four journeys expanded the right directory and selected the right file in the destination tab. Editor, Preview and stored workspace paths agreed.
- Collapse `Sub` again. From the other tab, use Search in Folder for `juniper`. The existing Maple tab reopened the path with the exact seven characters selected at offset 8. Close TrustNew and search for `route`. The new tab selected five characters at offset 7 under the lexical link. Both selections remained in the session after Quit.
- With the previously loaded `Sub` collapsed again, search for `latealias` from another tab. The panel was empty. Add a hard link `Sub/LateAlias.md` to `Sub/Maple.md`. Both names had inode 786774. Without typing, the result appeared. Return reused the existing Maple tab, retained the seven-character selection and highlighted the newly listed name inside the expanded folder. There was only one document for the file.
- Remove only that new link during the same search. The result disappeared and Return did nothing. Editing the field to `maple` worked and selected the original name. The link count returned to one and the original SHA-256 stayed `d2315875272a7b244baf4663db49843b9585c46f3aceccb8cedd602a94098f90`. The original fixtures passed the post-Quit byte and identity checks.

## Regressions and earlier failures

The first two custom test app builds omitted support for `IndexWalkGate` and `FolderSearchGate`. Neither ran tests. The next run showed three model failures, and the panel test stopped before it had awaited its first query. Awaiting that query exposed eight failing assertions across the two tests on the original behavior. The settled-index, click and reorder tests passed with the first fix. Their location subsequently moved into the workspace refresh suite.

That first broader run then crashed during `automaticRefreshNeverReincludesExcludedOrUnreviewedReplaceTargets` while AppKit closed a SwiftUI sheet. The crash report SHA-256 is `eae6d5d946d7f7fd735e26166bbf9d25c63b8650faf60772193fe5164d44e358`. A separate run on the prior version passed that test and logged a table delegate warning. The 56-test control had the eight intended failures. The same [sheet problem](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-7953238569) predates the panel repair. The integrated code includes #480's change at `3fa87c76` to own the confirmation explicitly. The combined run passed 74 tests, and the empty-list repair passed 75 tests three times. Neither a successful retry nor a stack match establishes every possible cause.

Two fixture checks had shell errors after the UI observations. The first called a missing time helper after Quit. A later comparison looked for the separate restoration fixture in the wrong directory. Read-only checks from the correct context confirmed the session and unchanged fixture bytes. The first errors are retained.

## Scope and reproducibility

- Source for this change is `c3e64ec705d2a2f186c188eeb9a9bb9237865038`, with MacDown2 tree `449482211eb0e30bbb2aecb2a4752c21c440a3e1`. The final local integration also included #483, #487 and #490. These local integration commit IDs identify the measured inputs. The PR history contains the product changes.
- Run `swift test -c release --force-resolved-versions --no-parallel --filter FileTreeTests` in the MacDownKit package. All 106 tests passed. Run the same optimized test executable in the isolated guest, adding `EditorDocumentMetricsTests` and `gutterCaretUpdateStaysWithinBudget`. All 115 passed. The selection-only control performed no extra metric computation. The gutter check is a synthetic main-actor benchmark.
- In a separate Debug app with the serial Swift Testing entry point, run the following filter in the guest. It exercises the real app types, windows and workspace code with test-owned fixtures. All 121 tests in 13 suites passed in each of three runs (44.544 s, 41.733 s and 40.980 s). Hosted app tests have their own runner.

```text
QuickOpenModelTests|QuickOpenStaleOriginTests|WorkspaceIndexRefreshBehaviorTests|WorkspaceIndexFreshnessTests|WorkspaceIndexRootPublicationTests|FolderReplaceModelTests|NavigationOriginTests|DocumentActionOwnershipTests|FolderSearchNavigationTests|FolderSearchModelTests|CloseSheetContextTests|FormatChangeAnalysisMountTests
```

- Build the ordinary Release app and CLI with the committed package lock. The document declarations, embedded CLI and update settings passed. All 388 app files matched on transfer. The compiled localization check found zero missing routes in 16 catalogs. SwiftFormat and strict SwiftLint passed for 15 changed Swift files. The PR source and combined source both passed the string audit, catalog checks, ordinary compliance and strict compliance. The catalog counts differ by the additional message in #487.
- An independent code review found the empty-list, stale directory, abandoned read and automatic cleanup cases. The reviewer rechecked the changes through `c3e64ec7`. This is limited to the affected code and the recorded controls.

| Ordinary Release run | Local commit | MacDown2 tree | Executable SHA-256 |
| --- | --- | --- | --- |
| Initial | `8325502ef3cca59e7a930a3314a7f1a9425892dd` | `150e84843c5b66de773d4292608db238ed064c1e` | `0eb15ab292f9f858be0cd017883cd5edd2a1e4739ced5293f77084b96da67ae8` |
| Panel repair | `9a095022313f399fc81aa51dafdde4a6dad7776e` | `611ef270798cacba6c11a9ce0ddba9ed52757548` | `05e635d2ba1c5bca59914440aff3a36599a76973772d494a66c58c78d2ea5a9e` |
| Final | `7987353519752558529e4558fad44ec40db1fc26` | `f568ac6feb343ff2dec43ee67faedf3f5b622473` | `dbfed3f272158b77a2b7a650c379d084d763c7305b6968c4d6f200b71b8e1466` |

[The receipt index](receipts.sha256) identifies local logs, checked inputs, build manifests and screenshots by digest. Raw session data and desktop images stay private. These checks do not qualify a signed release candidate, measure input-to-paint latency or clear all the findings on #17.
