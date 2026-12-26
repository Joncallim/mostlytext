# Combined editor, recovery and Preview checks, 26 December 2026

## What was tested

The goal is to reopen the right document and return to the same text
after an interrupted edit, a rename or a jump in Preview. Check the
visible text, Undo and saved files together. A clean build or a
successful session write alone cannot demonstrate that result.

Tested commit `769646488e27a5d97734948932ff9ca581ca9be6`, tree
`5fa1500834de5c323401003a21274d5677ad1406`,
`MacDown2` tree `b4347a5356a18e90b1fbead5d8abdba8f60c3178`.
It includes the [file and format changes](https://github.com/Joncallim/mostlytext/pull/491)
and the [diagram retry](https://github.com/Joncallim/mostlytext/pull/493).
The document and editor changes are in
[PR 494](https://github.com/Joncallim/mostlytext/pull/494). Preserve
the [failed navigation and first-window timeout](../hidden-editor-2026-12-24/README.md),
[composition checks](../marked-line-numbers-2026-12-24/README.md),
[Redo after restoration](../redo-recovery-2026-12-24/README.md)
and the [interrupted writes and moves](README.md).

## Build and source checks

The arm64 Release app and CLI built with the committed package lock
(SHA-256 `d2dd15d953af25c574cd6b322a6d3cc684aeb5f1c29b4a59c8d77f7043c147ec`).
The embedded and standalone CLI matched. All seven document declarations
passed the metadata check. The local packaging check used ad hoc
signatures with the two Quick Look entitlements, no update key and
no submission. This does not verify a signed installer or upgrade.

* SwiftFormat 0.63.1 and strict SwiftLint 0.65.1 passed on 80 Swift
  files changed from the file and format branch at `4ce6e622`.
* The compliance suite ran 502 tests. The off-macOS refusal check
  skipped on macOS. Everything else passed, including the two
  compliance checks with zero unverified items. The preflight,
  execution and document scripts passed 39 tests. Four app test
  runner tests and 64 localization controls passed.
* Render failure localization passed for three views, 15 diagram
  routes and 15 PDF routes. The parser, runtime notice, position
  classification, residual and compiler runtime checks passed.

## Strings in the combined app

Start from the [earlier inventory](../document-save-2026-12-23/qualification.md).
For the combined tree, generate the Xcode project, pin and check the
package lock, build both Release schemes with
`SWIFT_EMIT_LOC_STRINGS=YES`, then run
`compiled_string_coverage.py` on the Release intermediates. Compare
the resources of the resulting app with all 16 catalogs and the
four sets of document labels. The checks have different scopes.

| Check | Result |
|---|---|
| SwiftSyntax, including both Quick Look targets and parser packages | 868 files, 4,883 literal sites, no parse errors |
| Hard-coded string guard | 864 files. The one reviewed literal is the Markdown code sample in Appearance. The four extra SwiftSyntax inputs are tree-sitter adapters. |
| Plain string checks | 853 inputs and 61 selected sites. No plain exception. |
| Compiler coverage | 852 app, CLI and MacDownKit sources, 748 distinct keys and no missing route. The hash-pinned Quick Look test probe is excluded. |
| Catalog and translation structure | 766 entries. All 64 catalog and language combinations were checked, including 50 plural records with 140 leaves and nine document labels in each language. |

Compared with tree `3fd581aa`, the only new catalog entry is
the fallback recovery warning. It ships in English, French, Japanese
and Polish. Of 20 added literal occurrences by value and count, 13
are identifiers or identifier fragments, two are localized Retry
labels, one is an icon, three are path characters or a suffix and
one is the warning. The final two path separators are in the sidebar
move code. File names and example Markdown retain their authored text. The descriptive high-contrast theme labels use the
catalog. Named themes keep their own names. The four wider review
notes in the older ledger still cover presentation, proper names
and translation review for themes, snippets, file formats and Finder.

The raw resource comparison **stopped on one difference**. English
uses the source key `Line %@, column %@: %@` for a positional catalog
value. The complete values and comparison report were byte-identical
to the preceding app at tree `17daee14`. Continuing with the same
built product, all three rendered comparisons matched, including
Unicode, a combining character and a percent sign in the input.
All 3,014 lookups matched (2,995 through language bundles and 19
English math keys through the module fallback). The 41 non-English
values identical to English include format tokens, product and
encoding names and shared terms such as Format. They remain part
of language review. This
checks source routing and values. Final language, visual, keyboard,
assistive technology and signed package checks remain open.

| Receipt | SHA-256 |
|---|---|
| Compliance and source controls | `f6b0d7f44bcbcd07608d953395257216158c839a36998f5574e55fa3df5ae78d` |
| Compiler inventory | `14d05f40d3684a1b0ffe1bf82c7faaea0973d5d9e74b784ffcc941ca74e89d49` |
| Raw comparison | `35bc71b71a9c61aa6d1c7cb0bcdf3ffb6ee73ca6061075661391a59d302c6a4c` |
| Values | `7303235baed3c49c2a9bb4585da1e7bd3cf75fcdbcb4dbe2ffde9a56e716bf64` |
| Bundle readback | `0ead193ef77caa638b46eac4ec7e054c289eb71f95d7df24cb6f1b5766d8410b` |

## Later editor and file checks

Foreground runs used a private macOS 26.6.2 guest. The test build
starts Swift Testing serially inside the app process, with selected
app tests compiled into that target. Ordinary keyboard checks used a
separate installed build without the test entry point. Package checks
used a separate locked SwiftPM build and verified the files before and
after transfer. These are engineering checks. They do not qualify an
installer, replace the standard hosted jobs or count as repetitions
of a complete release suite.

| Commit | Selection | Passed | Seconds | Local log SHA-256 |
|---|---|---:|---:|---|
| `76964648` | Debug app, 56 suites | 366 | 372.441 | `5b56f4090182a513d814f01efead2e328cdb49c379209ef05226c6efabb261d7` |
| `76964648` | Release app, 56 suites | 366 | 362.460 | `5979574a31e504f5c6c4be8a217837e06bf5b55548fd8ed33e8cfe04a4ecfae7` |
| `76964648` | Separate Release two-window Save As | 1 | 130.930 | `ffd68ad28d1fa8bb42c19c374df426c169215bb8d28ff5dddcda753d2215c86a` |
| `73bc15ad` | Debug app, 57 suites | 374 | 437.870 | `7add2e6bc0ea170263854b31c2c99755cdc4d3636b45561617f70d41b38fd499` |
| `73bc15ad` | Release EditorCore, Highlighting and Themes, 190 suites | 1,357 | 285.033 | `5e053a76baff24ffe87fa2fac256079f07f96e768227677c0d359435e35803a9` |
| `73bc15ad` | Separate Release lifecycle and visible oracle | 2 | 10.196 | `c02c71875b508084ba4b3bd508d9bd17ae5ed7a5f77e644686cbdb6aa2cca2b6` |
| `6155e746` | Release app, 57 suites | 375 | 395.764 | `efc01f291e54e1d8f9984e16b559b8d7247248f7345fbde1f75d3cbae347290c` |

The two-window test moved through the actual Save As panel after a
competing writer had taken B. Cancel kept Retry available on A. A
second attempt wrote the latest 19 bytes to C, including CRLF,
accented text and a variation selector. The first two files and the
neighbor were unchanged. Only C became clean. The test used a real
panel in the mounted host with local fixture setup.

The larger package selection skipped 15 opt-in tests. Two were
then enabled separately. A mounted 100-caret insertion in a 1 MB
document took 18.744125 ms. The synthetic 8 ms gutter loop and the
bounded 10 MB case passed. Visible parsing agreed with the independent
oracle in the measured lifecycle cases. Moving to the tail took
95.278 ms. Keep the [failed timings and hosted
results](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8088503961)
with the 50 ms goal for 1.0.1. A passing correctness assertion does
not turn that timing into a pass. Each wide app run and the large
package selection logged a TextKit nil-content-manager diagnostic
once. The original [parser trigger](https://github.com/Joncallim/mostlytext/issues/19)
remains unresolved.

### Three real windows

Each run measured the whole process with three file descriptors
watching files and three watching parents. The same windows then
remained open with the observations removed and restored. Each
cell gives elapsed seconds and interrupt / platform idle wakeups.
The last column gives wakeup counts for an external change.
These samples include the UI and test host. They cannot identify
the cause of each wakeup or qualify a final installed app.

| Build | Watching | Removed | Restored | Change |
|---|---|---|---|---|
| Debug `76964648` | 20.890, 166 / 150 | 20.778, 162 / 134 | 20.803, 159 / 142 | 11 / 11 |
| Release `76964648` | 20.810, 187 / 165 | 20.823, 165 / 146 | 20.866, 174 / 157 | 13 / 11 |
| Debug `73bc15ad` | 20.675, 167 / 157 | 20.769, 154 / 140 | 20.793, 148 / 139 | 12 / 12 |
| Release `6155e746` | 20.825, 169 / 156 | 20.704, 161 / 152 | 20.791, 161 / 148 | 13 / 13 |

### Undo across a save

Tested `6155e746491cd3939f2b38784c08ec4e94b2f482`, tree
`b2b77382292e5e1c7a1aee4c549e480a907c9483`, MacDown2 tree
`58ff3c55f156c5e58f77b263feedefeb0040f6e7`. This includes
[the saved deletion repair](save-undo.md). Earlier [mixed line-ending
checks](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8088173465)
preserve both originals. See also the [unwrapped editor
checks](../hidden-editor-2026-12-24/unwrapped.md).

| Item | SHA-256 |
|---|---|
| Installed arm64 Release app executable | `e1b3fc7e0c6997622d1997cac68b8d754f53a046c39c4960b194236fc043d84f` |
| Ordinary transfer archive | `f4488c3c407c0a57710dad9de4383962e98232f9d7d98c0902bae80b3002800e` |
| Mounted Release executable | `8b9fe83a3e182198aad8289bc329aef7eaa70f887992b21c8615c1e0596abcfb` |
| Mounted transfer archive | `da42559d7de8d885b978bd2d8a8b273ad753b065f24fcb5403b1d7161a23b81d` |
| Compiler coverage | `7db385c63efeb1f6da53caed4469aa6d046b16fc7245cc327b085a03356194b9` |
| Bundle readback | `f266877d8b2420e9f4536fc0a9bfaf7291faabccc1656ad4f9c3a147412dd0e8` |

All 23 changed Swift files since `76964648` passed format and strict
lint. The catalogs, document labels, raw comparison and values matched
the earlier build. Removing only source line numbers and ordering
the keys left the same 4,883 SwiftSyntax sites. The first audit
stopped on a moved line and two obsolete source hashes. Comparing
all 61 selected sites found the same files, literals, kinds and
routes. The localized Untitled fallback moved from line 69 to 70.
The other source change renamed the Save setup call. Only the two
hashes and the locator changed in `93671e52`. No checker changed.
The first log SHA-256 is
`b0b8e534b783c73c2f20f3b6bd9bf219fa58ff6405c8f79bc46b33927590111a`.

The full recheck on `93671e52` passed with the same single
platform skip out of 502 compliance tests and zero unverified
entries in ordinary and release modes. The 39 preflight and metadata
tests, four app test runner checks, 64 localization controls and
the source and notice checks above passed. Log SHA-256
`137c1067c957cc1be182fe029569df7090613c61d54f45306306f413b72a8733`.

## Finder, Quit and recovery on the integrated app

The [Finder controls](finder-quit.md) reproduce the original lost
tab, then cover a deferred Save As, repeated moves, changes during
recovery and refusal to save the session. The final Debug guest
selection on `ad558cb4` passed 136 tests, including five ways of
interrupting the return of a draft and four live watcher cases.

The same app sources were retained when including main at
`b382d153`. The complete Git trees of `ad558cb4` and `287e6c9d`
are both `977dbfad84a60aecc730f51fc74c62619e4d74fa`.
SwiftFormat 0.63.1 and strict SwiftLint 0.65.1 passed on all 94
changed Swift files relative to `d4a44989`.

The Debug FileCore and Workspace selection used the unchanged
MacDownKit tree `179f776323906ef5d4bdff250b751d024e8a30bb`.
The first guest run **failed**. Of 651 tests in 104 suites, 650
passed. The guest had no `xcstringstool`. The command returned
72 and the display-name test reported three assertions in
`FileFormatTests.swift` at lines 84, 87 and 88. The save during a
tab switch passed. Elapsed time 317.958 s. Log SHA-256
`c1160f36f60e93a891b6f94922f39205140d6ec28924e5532af2663e287f2305`.

The same test binary ran just
`plainTextDisplayNameUsesTheCompiledFileCoreCatalog` with Xcode
available and a temporary home. It passed in 2.247 s. This compiler
test does not launch the app. Log SHA-256
`6274b34d37d01a9e019a5d8224a65ac28b0b830e97bbf4dc58835c7bb6e71898`.

A fresh integrated compliance run on `ad558cb4` passed 501 of 502
tests. The only skip checks refusal on a non-macOS host. The
locked Sparkle signer round trip used no Keychain. Both ordinary
and release checks reported zero unverified items. The 39
preflight, execution and metadata checks, four app runner checks,
64 localization controls and the parser and renderer source and
notice checks passed. Log SHA-256
`f277e3fa18f66e07e59895f341c772ad640b1dd5940fb3e81fb800f57e120498`.

The ordinary arm64 Release app and CLI built from `ad558cb4`.
All seven document declarations passed. With only source line
numbers omitted, the same 4,883 SwiftSyntax occurrences compared
equal. SHA-256 of this ordered comparison
`ea74738b28cccde8963d097fb8f8691f31657badb20d065040057d1b83ff42a2`.
All 748 compiler keys had a route in the 16 catalogs. The raw
comparison reproduced the same single positional format exception
for the English line and column error. All 3,014 English checks
including the three format comparisons passed. The local ad hoc
app executable SHA-256 was
`b9de9bd65e72ed6fd8d2d583bdd84b6aba9622448ddad51cb2b610253b88d040`.
Build summary SHA-256
`17ef4c5cdfb0d18440aaed534ed6a270396db7dd656c4a9d63848d2d901a8bc7`.
There was no submission. The diff from this tree to `2a1cbbd5` changes
only `CommandStdinIntegrationTests.swift` and
`CommandDocumentAdmissionTests.swift`.

## Piping a draft into the app during autosave

### First result and timing

The [first joint run](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8090006705)
on `ad558cb4` failed. Of 384 tests in 57 suites, 383 passed
and none skipped in 447.486 s. The 11 opening cases in split
Preview and the Finder cases passed. One TextKit diagnostic was
logged separately. The Release test host executable SHA-256 was
`70d7180c07d1773e34d534229eb9304c3a927c7197c7f869cf98221f9027d066`.
Log SHA-256
`e5ea9515e6f8ccbe3f97b6210ec86baef8d1461323df868ddcbbb80fc1d863ef`.

`admittedPipeAloneCanPublishItsStageAfterInterveningAutosave`
threw `.timedOut` in `CommandStdinIntegrationTests.swift` at
line 356 after 32.389 s for the entire case. The only timed wait
polled for a terminal reply for five seconds. It threw before
checking the saved sessions and the restarted drafts. At
`6155e746` this case had passed in 1.193 s.

The original process ran in the guest from 09:36:11 UTC on
26 December. Its first four suites and the preceding tests
in this suite took about 48 s in total. During the failing case's
approximate interval, the guest recorded a 27.577 s gap between
messages from process 38897. The temporary files were on disk2s5.
The guest kernel recorded the following APFS flushes on disk2.

| UTC | Transaction | Time to sync and write the superblock |
|---|---:|---:|
| 09:37:06.514 | 101197 | 4.167647 s |
| 09:37:15.701 | 101198 | 4.535242 s |
| 09:37:29.493 | 101199 | 4.376269 s |

The message gap runs from 09:37:02.474 to 09:37:30.051.
These are volume measurements. They do not identify the file,
time the main thread or establish which operation delayed this
reply. Filtered timing excerpt SHA-256
`7baf654703e7aa1a651c371dc097f8482580834ca4ecea4b4aa92ea4a4d79593`.

### What the test now checks

A separate Release control on the same tree at `287e6c9d`
held the preceding job in the real stdin queue. Submission
returned in 0.131 ms. The old poll expired at 5.006 s with
no attempted session writes, no staged document and an
empty, nonterminal mailbox. On release, recovery completed
at 5.314 s, the one-tab and two-tab writes started in that
order, the command finished at 5.437 s and both drafts were
restored at 5.450 s. Without the hold, both observations
finished within 0.403 s. The unchanged test also passed.
Control log SHA-256
`4610819a388a135a6132ee52adb91d9f9ceb8e5fc85108b1ab9d5dd4568cbb23`.

At `7eb99f15` this case uses the same
[completion signal](../redo-recovery-2026-12-24/README.md#distinguish-stdin-recovery-from-session-readback)
as the uncertain-write test. For a fresh request the receiver
calls the handler, finishes admission, then signals completion.
The overall 40 s deadline begins before direct submission.
The five-second publication budget starts at the first recovery
checkpoint and includes the intervening autosave, retry and final
reply. Neither the main-actor handoff nor socket delivery runs
in this test. Production deadlines, recovery and general polling
helpers are unchanged. All 13 selected tests passed in 22.866 s.
Log SHA-256
`cad859e758bc616783b1021ad2fef4f67251b0be9af06f132c8e4133479d129e`.

Following independent review, `2a1cbbd5` also reads the session
back at both verified writes while the stage is hidden and the
mailbox is empty. The first contains the original draft alone.
The next includes the piped draft. Check both identities and
recovery epochs, the exact reply, and both restored IDs and
UTF-8 byte sequences. A later save cannot hide a wrong
intermediate session. All 13 tests passed in 21.176 s. Recovery
and publication in the affected case took 0.251 s and 0.138 s.
Log SHA-256
`3ad18178bbc6fc2061ff5039d25cd099b8f6422ebe2dac277d7b31973709f721`.

### Does the wait still catch an actual delay?

Run the affected test normally and in a separate Debug copy on
`2a1cbbd5`. For the controls, hold the preceding entry in the real
stdin queue, pause for three seconds before each full sync of the
recovery ledger, or hold the final publication after the competing
autosave. The file and directory syncs still run. No injected
delays or diagnostic code are part of the PR. The guest's prior
session checksum matched after each process exited.

| Control | Result |
|---|---|
| Ordinary, then queued | Recovery and publication took 0.274 s and 0.148 s. Holding the previous operation for 5.649 s moved recovery to 5.982 s and publication took 0.182 s. Both passed. |
| Delayed recovery, original wait | The old poll expired at 5.007 s, with no staged window, session write or reply. First recovery completed at 6.876 s. The reply arrived by 6.979 s and both drafts restored by 7.014 s. |
| Delayed recovery, revised wait | Passed both verified writes, reply and restart checks. Recovery took 6.319 s and publication took 0.145 s. |
| Delayed publication | **Expected failure.** After 0.294 s for recovery, the delay after autosave raised publication to 5.484 s. The sole failure was the five-second assertion. |

The independent review checked the two writes, timing and
ownership at `2a1cbbd5`. The controls establish that the test
can stop too early and that it still detects a late publication.
The precise wait in the first failed process remains unknown.
Keep its verdict and the repeated release checks under
[the hardening policy](../../../RELEASE_HARDENING.md#12-test-evidence-and-flakiness-policy).

| Debug control | SHA-256 |
|---|---|
| Loaded library | `8333231404aedf6c5841573611cb3f9f8d8ec8d00bbe5e2e6dd8bfe92418b432` |
| Temporary recovery writer diff | `78d33bcb78f87ae7246feae29d1ff4ffc8e68ea9b1434510f7a88f9ba5e33656` |
| Ordinary and queued log | `4297e7b93e889573faf446528a094d228fe648333a75d98b8ad7056578059766` |
| Delayed recovery log | `92f13835e58044331a3fa60fe429ce078efd80fe0c7d229ea1e67995d88640c3` |
| Delayed publication log | `24b0ce9b2eb8e03d6215dbc64069ce14910bfeb8e4cda33ecbe9316eac642288` |

## Combined Release selection and actual Save dialog

Tested `2a1cbbd5d36f56a95c864911169e1f37a7b37f93`, tree
`30d610ac753248487190c72e8a3e0f34f4c98720`,
`MacDown2` tree `409cd7a0ff4fea721c8389fc5eb0c5a87720fb74`.
SwiftFormat and strict SwiftLint passed on all 95 changed Swift
files relative to `d4a44989`. The 129 direct inputs in the
guest build were checked, including both updated test files.
The executable contained none of the timing controls.

* The [second run](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8090554029)
  passed 384 tests in 57 suites in 452.868 s, none skipped. The
  affected pipe case passed in 1.062 s, including 0.250 s for
  recovery and 0.120 s for publication. The earlier TextKit
  diagnostic appeared once in the cancelled composition case.
  That case passed. The release candidate still needs its own
  repeated package and app suites.
* The Finder test that reuses the first destination passed both
  cases in 37.791 s. The guest again recorded slow disk flushes
  from 10:07:38 through 10:08:11 UTC. The longest reported
  superblock write in that interval was 4.662 s. Keep this slow
  observation separate from the correctness result.
* The [three-window procedure](#three-real-windows) again found
  three file descriptors and three parent watchers. Process
  interrupt and platform idle wakeups were 193 / 177 in 20.720 s
  with watching, 169 / 159 in 20.865 s with the same windows
  unbound and 171 / 154 in 20.866 s after rebinding. A real
  external edit produced 12 / 9. The counts mix all activity
  in the test process. They cannot isolate the cost of the
  watchers or certify idle use in the signed app.

### A second window with a different draft

The [Save As retry procedure](../document-save-2026-12-23/retry.md)
ran separately with the same Release executable. After the
user chose B, a different writer changed it. Retry presented
a real macOS Save dialog on A alone. Cancel kept A edited and
Retry available. The second Retry opened a new dialog on A.
The operator checked the three fixture files and selected
a fresh C in that same directory. Go to Folder initially
recalled an older location. No save was made there.

The test checked the selected file identity and all 19 UTF-8
bytes, including CRLF, the accent and the pencil character.
The original file, the competing writer's file and the neighbouring
file stayed unchanged. The neighbour remained edited throughout.
C was clean with no pending retry. The test passed in 116.454 s
including operator time. The guest session checksum matched
after both runs.

| Release test record | SHA-256 |
|---|---|
| App archive | `5235be58e0f192f7dc5a95ad79d2a0e0b75e747a8579d9dff252628505ee4b54` |
| Executable | `af9f9d02ca2b3b229f6660c2861a7e137f847830c9065c835cf721aa2e803ca8` |
| Combined log | `2f91d3b2a444d5ccc075c7a31163e4a168eaa8694152b53dd40cefc4c126cce1` |
| Save dialog log | `5486d6741d31f6676c4d316fc32235c4f82235fa61bf06156dfe1b2dfd2fe032` |

## Independent review after the repairs

Two reviewers examined the integrated code at
`93671e52ac05e68fc578e5672cd42c91bd87545e`. They checked
source and existing results independently. The foreground tests
above ran separately. The review repeated the areas identified
in [the first pass](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-8014191756)
as well as the changes in editing, presentation and release work.

* Editing and presentation included line numbering during
  composition, Undo, selection, the visible viewport, large-file
  measurements, managed theme fallback, Preview navigation,
  language resources, local renderer and Quick Look behavior.
  The JSON review covered duplicate keys, source identity, depth,
  formatting and stale selections. The JSONSupport tree stayed at
  `bd41bf4da1b9087dc966d9b0e44da44cca1a0e34`.
* Files and distribution included file-tree actions, search,
  conditional writes, document ownership, Save As, closing and
  recovery, the command-line entry point, pipe admission, migration,
  update consent, app identity, installation and signing scripts.
  This pass found a release-relevant **P2** in Quit during a
  Finder move. Reopening could lose the tab despite a successful
  save. The [failure and repair record](finder-quit.md) includes
  the cases found during re-review.

After that point the only production changes through
`2a1cbbd5` were in the external file controller and
the window coordinator. Each changed recovery boundary received
a targeted review. The final file review at `ad558cb4` and
the two test reviews at `7eb99f15` and `2a1cbbd5` found no
further blocking defect in their scope.

These are engineering findings. The exact merged revision,
outstanding ownership checks, hardware input, actual installed
workflows, new and recurring failures and the private and final
signed app gates still need separate decisions.

| Review | SHA-256 of local report |
|---|---|
| Files and distribution | `a9cf440a56dce3316a89a4f59fdb0def4adb9dabe6858c99dc0922e84684fa86` |
| Editing and presentation | `ef8c1a7d41a781821b758d25b00bf844e9b06a54aca87960af5718449bdb0b44` |
| Final Finder changes | `dc4e9afc10a30adb434aa7224bec437bbe667f155aa7943f39b100f436850209` |
| Verified pipe writes | `ce1efda510d7c6d4bf63ab0c42223178486801a9c9dfc8814e55905259a581e2` |

## Restored drafts during launch · 26 December 2026

The [first hosted failure and the two competing saves](../document-save-2026-12-23/launch-recovery.md)
now have a regression on both branches. The editor changes already
included the repair. Integrating [the launch checks](https://github.com/Joncallim/mostlytext/commit/5724bb46fc4679c265a9bc2f9b3a79c72a3e0621)
at `a7049cc1b168f8501985138bbafbb743275586f8` changed two test
files and two evidence documents relative to `938f55ed`. The app,
packages, command-line tool and release scripts match `ad558cb4`.
The combined tree is `7c1e4c2b76207019a4a90152db53d64c6066e050`.
The only conflict was the file inventory for the language audit. Keep the integrated editor record. The 64 language guard tests
passed and the scan covered 853 production files.

The targeted re-review of `370a1611` confirmed that the new tests keep
the timer handle even if the task has already run, still reject a retry after
two real file observations, and preserve the original folder
fixture. The [first failures and corrections](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8091939224)
are still recorded. The two launch test files match the reviewed
ones byte for byte.

All 159 tests in 15 suites passed in 270.210 seconds, with zero
skips. This was a serial Release run with a separate Swift Testing
entry point in a foreground macOS 26.6.2 guest. It included recovery
during launch, Quit, a second file change, interrupted pipe writes,
Save As retries, moves and reuse of the old name in Finder, and
restoration of editor and Preview positions. The earlier 384-test
run above retains its own scope. Neither run covers the signed
installed app.

Checked 1,667 Swift inputs in the guest build directory. Compared
1,381 local package files to the checkout. An old SwiftPM cache path
no longer existed after a move. The check read the 25 repositories
at their present location and matched each working tree and commit
to the lock, inventory and software bill of materials. The generated
lock matched the committed one. The opt-in update signature test
also passed with the pinned Sparkle 2.10.1 tool and a disposable key.
No production signature or public update was created.

| Local record | SHA-256 |
|---|---|
| Release guest archive | `c30d30d4652892e3907cf04f82b6df5394c07076860c61274145a69fe55d049d` |
| Guest executable | `79dfa426b98c1cf76ae223d890e07fe6378e6068853a53eaeede446213b5c104` |
| Combined Release log | `91e503b5897aea3f5a0b0621da1c9474693d394087bb6232cf7fa913d32ac71f` |
| Locked checkout comparison | `337e02bca0ee62779613e9a3c48edd763c11a09b8c30d8f9c831572223942d0a` |
| Offline signature check | `0b0bdce90e2315fb374264d12ae3ab51e83e8c71c4ec9f5c1415034057178d0e` |
| Timer and fixture re-review | `4b69d30b2a7914da1e433125e01a6bb030d50734de650ba4ae6a07d2fd385c27` |

## First jump on the combined editor, 26 December

A selection could leave half a point of the insertion line outside the
window. The [first jump investigation](../live-preview-2026-12-23/first-jump.md)
records the original hosted range miss, the smaller local clipping failure
and two stale corrections during a resize. Only the latter defects have
a demonstrated cause and a failing control. Keep the hosted miss on #5.

The combined revision `175afcd806a92014479f9ff747f98c195347d903`
has tree `3a3eb96e180c14f0cc33306044b3e66b96fba9ba`. Relative to
`0a820644`, the only production change is the immediate selection reveal
in EditorCore. The existing app, command line, launch recovery and Finder
results above retain their original scope. The packaged source comparison
matched 1,382 files, the 198 copied test files and all 25 pinned revisions.

In a fresh disposable macOS 26.6.2 guest, the locked current-line package
passed 80 tests in ten suites in Debug (83.661 seconds) and Release
(38.963 seconds), with no skips. The selection was

```text
ViewportCaretReflowTests
EditorSourceRevealTests
EditorAnimatedJumpTests
EditorLargeScrollGeometryTests
EditorGutterViewTests
EditorGutterViewDrawPathTests
EditorGutterLayoutTests
EditorExternalViewportIntentTests
EditorScrollAPITests
EditorGutterBaselineAlignmentTests
```

Three more fresh Release processes each passed all five tests in
`EditorHundredCaretPerformanceTests`. In a mounted 1,000,000-byte editor
the 100-caret insert took 8.068, 8.069 and 12.690 ms. The clock covers
the insertion call. The test separately checks the primary caret, all
ranges, line index, one Undo and Redo. It does not time a visible highlight.

An additional Debug run used test-only instrumentation in a separate copy
of the harness. The production files stayed unchanged. All 1,284 edge
positions passed, including the eight earlier misses. So did 24 starting
geometries, 48 resize cases, 48 focus cases and five horizontal positions
beside the ruler. In each group of 48, the scroll reached the requested
layout check
during the jump in 20 cases. The guest and its cached image
were removed after testing. These checks do not qualify a signed build.

The normal and strict compliance checks both had zero unverified entries.
The default suite passed 500 tests and skipped two. One applies only off
macOS. The other is the separate offline update signature check above.
Its test, signing script and dependency lock have identical hashes here.
The 64 language checks, SwiftFormat and strict SwiftLint passed.

| Local record | SHA-256 |
|---|---|
| Combined source comparison | `96389ef29ad091fce532de5e72f521f9a7d68728d703296c4a101974eddf62d1` |
| Debug test output | `b234e1555c2bd430c47232e6de36c6e94879ce350c56e67331b0ad23bf66b8ff` |
| Release test output | `e56cf5f898a58f9007714d87536408173b9e5192d9976024805ab61942a5b43c` |
| Additional Debug output | `20cb96b9d60ed63036a521d90a7468aff52059a0e0b9d7d85583fad7eeb3e557` |
| Guest results including first failures and all three timings | `40574978281b08c4933858eb7bccce5a4f0f4004ebb013d84dea68135e5ef640` |

## Restoring the column with a permanent scrollbar

The [resize investigation](../hidden-editor-2026-12-24/unwrapped.md#a-column-still-hidden-after-widening-the-editor)
connects both [first hosted failures](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8097166169)
to the mounted reproduction. The tested product revision was
`a42d2f0b7634dc2d4c76b3a67acadead8519efa0`. Its MacDown2 tree was
`3bd871df35f58b1ec4655c5b0d04c6882434b736`. Comparing the previous
hosted inventory of 1,915 files, the only changes were the reading
position implementation and three test files. The locked package
matched 1,382 inputs including the 198 tests projected into the
hosted probe. All 25 pins matched.

The disposable arm64 Mac ran 26.6.2 (25G83). The earlier test passed
with the default overlay scrollbars. The explicit permanent scrollbar
failed in both configurations. Four new interruption controls initially
failed to put the caret on the required row. The fixture now turns off
scrolling past the end and checks the position before the interruption.
The corrected controls exposed the late scroll failure. Independent
review found a selection case that failed on the first repair. Both
first failures and the fixture failures remain in the local record.

| Mounted test group | Debug | Release |
|---|---|---|
| 2× display, EditorCore and viewport reflow | 1,032 in 117 suites, 110.748 s | 1,032 in 117 suites, 62.853 s |
| 1× display, the ten viewport suites listed above | 81 in 77.840 s | 81 in 40.248 s |

Both configurations passed without skips. The 81 are a subset of the
1,032. Both display modes used 1,024 by 768 points. In each, the two
focused methods passed all twelve combinations of owner and scrollbar
style and seven interruptions. These include same-position navigation,
a late selection change and a one-pixel move with a live scroll
notification. The extra Debug probes passed all 24 window and offset
combinations and all 30 offset samples at each density. The original
2× probes missed 18 and 19 respectively. The guest, cached system
image and test executables were removed after log and checksum checks.

Three fresh Release processes passed all five 100-caret tests each.
The mounted million-byte insert took 7.880, 9.632 and 7.389 ms. The
highlight timing target remains scheduled for 1.0.1. The earlier
[vertical range miss](../live-preview-2026-12-23/first-jump.md)
remains unexplained. The targeted review and combined review found
no further high-priority defect in the repaired paths.

The locked Release app and standalone CLI built with Xcode 26.6.
The first local lock comparison paired a raw file with its digest
record. Comparing the two raw locks and the two digest records
separately passed. The embedded CLI and seven document declarations
passed. Both compliance modes and the strict unsigned app check found
zero unverified entries. Of 502 compliance tests, 500 passed in the
default run. The opt-in Sparkle test passed separately using a
temporary key. The remaining case applies off macOS.

All 64 language checks passed. Across 852 compiler inputs only the
reading position file changed digest. All 748 keys retained their
routes. The raw English position format exception described above
was identical. The three formatted comparisons passed again, as did
the 3,014 lookups. These checks do not replace signed app acceptance
or language review.

| Local record | SHA-256 |
|---|---|
| Mounted test inputs | `252bf1e7c601c25116874d90e5b08b783f531be42c0090f3d612218a1ed190d3` |
| Guest logs including the failed controls | `734cd217cac8a0b72316d164cec1e66471d09fc371990d60ef4bb6cc8c374b42` |
| Debug editor output | `e32a08e1759710a5329ae4865c14fa8d52759fc47b5f5593bdc8fead841d22cf` |
| Release editor output | `e32379f9faa202805f39ca2fc3a884896d28b4ab14a4b23ccfff990b9b4b6b02` |
| Compiled language coverage | `e6d6e9345f29d5a534f5cadc2c29df72d7d38ad522dc170565e477d9245cae45` |
| Combined review | `0b18cdf252eeb923e4ff063609aedfdf4a206b41a3baac86cef81d7f1a6c8ae4` |

## Finishing all three Release Preview builds

The [first incomplete job](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8098415295)
reached GitHub's 35-minute limit while compiling the restored app's
tests. Its original build, selection check and expected failure with
the restoration removed are preserved separately. No restored result
was produced.

In ten recent workflows, counting each repeated job record only once
by run, name and actual execution times, 22 passing Release jobs took
up to 34 minutes 44 seconds. The 23 passing Debug jobs took up to
21 minutes 2 seconds. Allow 45 minutes for the complete Release job.
Debug keeps 35. The individual build and test deadlines, executable
identity checks, all six combinations and all 13 steps stay unchanged.
The parsed workflow comparison, actionlint and 30 controls passed.
Independent review confirmed the change in scope.

All six combinations passed on [34394752](https://github.com/Joncallim/mostlytext/actions/runs/51979623252).
The three Release jobs took 27 minutes 7 seconds, 28 minutes
37 seconds and 34 minutes 37 seconds from start to finish.
The [archive comparison](https://github.com/Joncallim/mostlytext/issues/13#issuecomment-8105822972)
records which checks failed after removing each behavior and
which passed after restoration. The earlier incomplete job stays
in the record.

## Undo after deleting a letter and saving

The [first app-suite failure on that revision](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8104832201)
was a separate problem. The [save test investigation](save-undo.md#checking-the-saved-version-in-the-full-app-suite)
records the rejected controls, the four failing cases with the save
break removed and the subsequent check with normal save behavior.
Only the mounted test changed under `MacDown2` at `90b36958`.
The app and package trees stayed at
`c157fdc524b5573adae8f366b5d449caf2316946` and
`c2342666e3e639642d7c9d4ff79ec382b8194565`, respectively.
