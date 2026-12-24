# Follow-up review for the software verification baseline

The [first review](../document-ownership-2026-12-23/README.md#what-the-first-repository-review-covered)
records the earlier findings. For the second review on 24 December 2026
UTC, two reviewers traced the document and rendering paths independently.
The integrator checked application startup, CLI and updates. These were
source reviews by Codex agents, with targeted review of each changed
boundary as fixes landed. They carry no independent legal opinion or
signed-binary verdict.

## Reproduce the comparison

Begin with the seven integrated branches at
[6c6998ba](https://github.com/Joncallim/mostlytext/commit/6c6998ba8a5c442a882966202f96d76cb417ff0a).
The eighth branch supplies the private updater changes from #483.
The inputs can be checked without launching the app.

```sh
git merge-tree --write-tree eb7d8da46ae6f1d61b8af14305b1763e2deb24c6 6c6998ba8a5c442a882966202f96d76cb417ff0a
```

Expected tree `3fd581aa4376e695b2aeb01b706bf4405d1af22d`. The MacDown2
subtree is `cb32226b779492fd54e9b455a93a918a22b18a63`. Compare against
the actual landed tree and re-review any changed product or workflow
inputs before using this review for #8 or #17. The [later integration](qualification.md) adds two CI scripts to the
review scope, corrects test setup and refreshes five inventory line
references. No production Swift or app resource changed between those
two integrations.

## Coverage and dispositions

Numbers #116 to #121 below refer to the original `Joncallim/macdown_2`
records. [Current owners](../../../ISSUE_TRANSFER_MAP.md) retain the
release checks.

| Area | Checks and findings |
|---|---|
| FileTree, indexed search and recent files | Traced stale roots and search hits, symlink boundaries, file identity after a move, reused paths, newer windows and the target of a delayed choice. The editor acquired after a first save could remain invisible to the file watcher. The [binding checks](selection-and-handoff.md) cover the repaired owner and recovery rebinding. |
| E22, JSON tooling and text fidelity | Traced mixed terminators, formatting, escaped and raw JSON spellings, snippet actions, text transforms, Undo, gutter and reading position. Verified the [primary and reload repairs](mixed-selections.md), including clicks targeting exactly one insertion. The [adjacent-line measurement](selection-and-handoff.md) identified avoidable repeated copying. |
| CLI, launch and updates | Followed command admission and receipts through stdin, tab publication and welcome-window cleanup. Reviewed the termination path, no suspended handoff before publication, startup ordering after restore and migration, the lifetime of pending receipts and the updater delegate. Traced the feed, public-key check and consent back to their owners. Imported settings cannot supply update authority. |
| Preview, math and anchors (#116 and #117) | Traced pager resizing, source and frame identity, math action binding, composition, late diagnostics, heading and contribution ownership. The Preview Only JSON jump now requires a matching source. The [navigation checks](selection-and-handoff.md) exercise Reduce Motion, reflow, detach, subsequent layout and the retained reading anchor. |
| HTML, resource access and export (#118 and #121) | Traced panel destination and resource-folder ownership, snapshot handoff, embedded and standalone output, PDF generation, local image resolution and WebKit isolation. No additional actionable P0–P2 identified in this source review. Installed file permissions and visual output still require candidate evidence. |
| File lifecycle, recovery and close (#119 and #120) | Reviewed filesystem baselines, conflicts, conditional publication, failed saves, retries, close and quit, and the [migrated draft selection rules](installation-drafts.md). Verified that rejected or superseded work cannot assign another editor's targets in the repaired cases. |
| E23 and Quick Look | Checked appearance slots, late theme changes, screen and print palettes, renderer cache keys, passive rendering and extension boundaries. The review does not establish installed Finder behavior or a final-candidate performance result. |

The first comparison used local tree
`3d3d65a2c22e44ba1c25046ad1c01efbe0622b1d`. The next integrated
comparison at `efc1c867c889556aab8d165e6a0cfdbebe1412ce` found the
hidden selection and Preview reload errors. The [subsequent checks](mixed-selections.md)
include the failed regressions, corrections and display probes. From
that comparison to the tested product, the only production source
changes were in the editor's content, scrolling, selection, text view
and secondary caret paths. A final drawing review checked the damaged-row lookup,
the selection ranges and the independent geometry and pixel controls.

The reviewers found no remaining silent normalization, reduction in
external-writer protection, broader file or network access or new
cross-module abstraction added to pass a test in the reviewed delta.
The [separate case-sensitive APFS check](installation-drafts.md#confirmation-on-physical-case-sensitive-storage)
confirms the previously synthetic directory comparison.
Very long unwrapped lines can still need work for every selection on
one row. The historical parser trigger (#19), prior local runner
timeout (#5), prolonged WebKit case (#15), deferred 50 ms highlighting
target (#18), localization review and exact candidate journeys retain
their own dispositions. Keep the full F/R ledger, final severity
decision and distribution checks separate.

## Later verification on 24 December

An additional pass found that retrying Save As could write to the
original file, a damaged managed theme could block startup and some
test fixtures could write to the guest's regular development profile.
The first two required product changes. The third required test
isolation. Keep the earlier results scoped to their respective inputs.

* [Failed saves and recovery](retry.md) covers origin, authorization,
  file and encoding choices, action visibility and a real save sheet.
  Its [storage comparison](retry.md#keep-test-data-out-of-existing-profiles)
  covers the fixture correction and separate-process reruns.
* [Startup with damaged and missing themes](../migration-window-2026-12-23/managed-themes.md)
  covers refusal, fallback and repair on a managed installation.
* [The tested source](https://github.com/Joncallim/mostlytext/commit/a95fa1cc23b4c198c8dedda5d0928ab1be6e5524)
  includes the updater and installed-file checks from main at 411216c0.
  Its MacDown2 subtree is `278607a2463565bb3cfbddf686299bdd78c2109f`.
  After 4137b5fd only test fixtures changed. The locked Debug app test
  build succeeded, the localization inventory matched all 861 parsed
  Swift files, and both compliance checks reported zero unverified
  items. Earlier pin, fixture and harness failures remain recorded
  with their scopes.

Review the landed tree before using this evidence for the final review.
Keep the actual signed journeys, language review and publication decisions
separate.

### Release measurements on the integrated source

The a95fa1cc Release test bundle ran serially on a macOS 26.6.2 arm64
guest. The shipped path and the probe have different scopes. Run the
locked Swift Testing selection with `MACDOWN_VIEWPORT_DISPLAY_BENCH=1`
and filter `ViewportDisplayBudgetBenchmarkTests`. Use the mounted window
and the real storage, publication, styling and display readback boundaries.

The first insertion changed 1,060,414 UTF-8 bytes and 1,060,411 UTF-16
units to 1,060,415 and 1,060,412 respectively. All ten edits matched
the independent oracle and preserved the expected editor and binding
text. Each showed nonblank sampled glyphs in the expected accent color.
Only two met 50 ms. The [earlier hosted run](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8006377051)
missed all ten. Preserve both results. The time target is deferred to
1.0.1. The test's successful exit describes correctness and collection.

| Edit | Input to display readback, ms |
|---|---:|
| Beginning | 22.1 |
| Middle | 46.7 |
| End | 60.0 |
| Delete at start | 129.4 |
| Word boundary | 51.0 |
| Unicode replacement | 86.9 |
| CRLF replacement | 91.9 |
| Structural newline | 95.1 |
| Shrink | 56.7 |
| Grow | 53.3 |

The other 17 tests across six suites passed. Select
`HighlightPerformanceTests`, `EditorPerformanceTests`,
`EditorHundredCaretPerformanceTests`, `ViewportCacheRetirementBudgetTests`,
`MarkdownViewportBudgetBenchmarkTests` and
`ViewportHighlighterBudgetBenchmarkTests` with
`MACDOWN_VIEWPORT_BUDGET_BENCH=1` and
`MACDOWN_VIEWPORT_CACHE_RETIREMENT_BENCH=1`.

* Full parse plus query on 1,000,008 bytes took 226.879 ms under the
  500 ms ceiling. The 100-caret insert took 9.334 ms. The gutter test
  met its 8 ms best-trial budget. These measure separate components.
* In the 1,048,804-byte mounted highlighter test with the viewport
  enabled, open took 715.297 ms and the twelve word-edit settlement
  times reached 6.812 ms. Undo took 9.270 ms and Redo 8.300 ms.
  These include waiting for the parse and explicitly requesting paint.
  They cannot establish the synchronous viewport slice or replace the
  edit-to-display test. No full-app open-time pass follows from these data.

The transfer archive SHA-256 was
`bde27785269292c87fa909f56de7fe93b5a558bef0dd5f3ac3b6e7ef04d947d0`.
The display and component logs respectively hash to
`b2bdc77a24a583e2a53007d2706d9793ee4950d556fdc321a736727079a3589a`
and `1f1bb5101ad8cf15a9bb9d9e5c4896b53706f826ac38ae85f7cf5b7bb856cbeb`.
