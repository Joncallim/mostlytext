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
