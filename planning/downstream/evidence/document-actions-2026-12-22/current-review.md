# Review of late saves, recovery and visible document content

The user’s chosen file, the saved session and the visible document must
still agree after a delayed action returns. The [design and earlier
evidence](README.md#review-of-the-installed-file-and-navigation-paths)
describe the ordering rules. This pass found real overwrites, a lost
retry target and a missed Outline selection. A successful retry alone
would have hidden each one.

## What changed and what failed first

| Boundary | First result and correction |
|---|---|
| File identity and focus | Four package assertions failed in 23 tests. Mounted Recent and Preview actions, with both new and existing targets, could take the next word from a newer editor. Capture the intent before dispatch, check it after suspension and record the file actually opened or written. A new file at a familiar spelling does not inherit the old identity. |
| Source fidelity | The activated controls found 24 mismatches for indented Mermaid, D2, DOT and Graphviz blocks with LF, CR and CRLF endings. Use the parser’s fence content and retain the original source for navigation. This includes a deeply indented delimiter that is content. No renderer resource changed. |
| Input and status | The first two fixture setups were inactive or held the wrong window. Later controls used an unmounted Find bar, then a constant binding. With real ownership and a live binding, eight failures remained. Matching an old query or the length of text was insufficient. Compare the exact source. Reconcile after composition ends, including a last edit delivered between two end notifications. The controls exercise identical paste, marked cancellation, stale matches, selection and teardown. A separate 49,152-grapheme probe reduced repeated status reads from 2,162,674 UTF-16 units over four queries to zero. |
| A competing writer | Seventeen assertions failed after replacement. Three more caught a writer restoring the prior contents in place. Reopen the rooted destination and verify identity and bytes. An uncertain result after publication must never enter the prepublication retry path. Six alias assertions failed before verified writes were chained across admitted spellings, including a symlinked parent. The eleven selected source and test directories matched the package subset used for both final runs below. |
| A failed standard-input handoff | The first two 293-test runs passed. The third saw two session publications instead of one. Held cases exposed unreadable and competing sessions. A window which never joined the pool must not schedule an empty autosave. The corrected 37 tests passed, then all 293 passed three times. A pending timer from an existing window still overwrote a competitor in one of 38 cases. Retire only the captured timer when the authoritative read fails or differs. All 38 passed and the expanded 294 tests passed three times. |
| Recovery during Quit | An obstruction in the recovery directory must block publishing, keep the session bytes and retry with the same store and window after access returns. The first late-removal fixture advanced the generation, so could not show the bug. The corrected control observed a second write and a missing retry target at unchanged generation. Recheck the cleanup owner after the final suspension. Preserve the existing Save As exception only for the publishing window. |
| Native headings | Separate each window's launch session. This fixed the wrong table-of-contents link but left the 1 MiB failure. With one key window, the right heading was visible while the retained source selection was still 1,048,576 instead of 1,048,236. An explicit Outline jump in Preview Only now remembers the selection in an exact, idle retained editor. A canonically equivalent, byte-distinct source must stay untouched. In-document links still scroll only. |

## Hosted failure and isolated rechecks

[The first hosted run on 8d4b43a9](https://github.com/Joncallim/mostlytext/actions/runs/51169220012/job/158034417804)
passed 4,183 package tests in 618 suites. The app run recorded six issues
in five tests out of 942. Both cancellation checks stopped before the
file load or root rebuild. Trigger cancellation at those events instead
of counting calls. The other failures involved cleanup, the 東京 link
and the far Outline heading. The first isolated reproduction had twelve
issues including fixture preconditions. After isolation, two remained.
The first dedicated selection fixture used the wrong heading depth and
a live session timer. Correcting those assumptions left the matching
source failure. The cleanup and heading controls now pass together.
The initial Debug and optimized host builds omitted test support
(`ScriptedRecoveryExecutor` and `EditingAssistIntegrationSupport`
respectively). Both failures are recorded separately from executions.

| Inputs and method | Result |
|---|---|
| Temporary SwiftPM subset with unmodified target declarations and matching directories for JSONSupport, FileCore, FileTree, TextFilters, TextSearch, Workspace and their five test targets. Serial `swift test --force-resolved-versions`. | 991 tests in 157 suites in Debug (123.613 s) and Release (109.575 s). |
| PR product tree `515a3843d746be52b6275bf565873fedf9ca1e97` at `18e6221f`. Debug app host in the isolated arm64 macOS 26.6.2 guest. | 45 in six suites passed. Then 321 in 46 suites passed three consecutive times (257.376, 205.135 and 177.707 s). |
| Local integration of this product with the other reviewed branches. Tree `92a62b89da8125c41e2ab6eafa9ad9d24c76688d`, MacDown2 `71eaf406810a249fc377aed8558c932fee7f91b4`. Release host with optimization and testability, including the editor package controls. | 475 tests in 66 suites passed in 181.793 s. First recognized overflowing viewport in 1.276 s, replacement in 1.119 s, offsets 751,398 then 16. |
| Unmodified integrated Release product build with the committed dependency lock. | App and CLI built. Seven document declarations, embedded helper, update fields and 744 distinct compiled keys in 15 catalogs checked. Both snapshots passed 75 localization tool tests and both compliance modes with zero unverified items. Lint and format passed on 195 changed Swift files. |

The app hosts replace the entry point in a scratch copy, compile the
selected tests with the app and launch Swift Testing serially through
Launch Services. They use real windows, an isolated profile and a
foreground check. The 1,048,576-byte, 1,048,576-unit fixture had
24,962 blocks and SHA-256
`ab324bbbd9e042518abac16949cd8258ef3b6ca3b33c1fc2aeea057935216173`.
The tests invoke the Outline action, verify visible text and check
navigation, edit, undo and a paragraph across the page boundary. They
do not measure the separate edit-to-visible-highlight target or prove
a physical row click in the final installed app.

The three Debug runs logged 2, 8 and 8 AppKit table-delegate reentrancy
warnings during folder operations. The Release host logged 8. A
sidebar variation also logged the warning. The source is unconfirmed.
Independent static re-review of the changed ownership, cleanup and
navigation boundaries found no remaining P0–P2 in those changes after
the late cleanup guard. This leaves the warning, full hosted validation,
signed installation, update and final integrated review to reconcile.

[The machine-readable record](current-review.json) includes first
failures, input and log digests, repeated runs and screen capture
hashes. Where a test used local edits, its tree is the base plus the
recorded patch under the stated path, before test-host instrumentation.
The local integration commit identifies a private test build. No private document, key, installer or screenshot is included.
