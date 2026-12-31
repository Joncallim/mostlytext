# Editor and external-file native checkpoint — deferred 16 November 2026

## Current procedure · 31 December 2026

The private Release checkpoint needs the MostlyText team's local Apple
Development identity on the build Mac. The standard test account needs no
signing key. Preparation uses manual signing with team `968BRM85G5`, keeps
the app's hardened runtime and library validation, and requests neither a
provisioning update nor app registration. It does not use Developer ID, send
anything for notarization or change the product's distribution settings.

An [earlier stage](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8255503247)
passed the seal checks but macOS refused to load FileCore before the first
test. Deep verification alone did not guarantee a shared team. The checkpoint
now verifies the development certificate and team on both hosts, both test
bundles and their embedded libraries. It checks for embedded copies of the
package frameworks even when Xcode includes linker output elsewhere in the
plan. Missing copies, invalid signatures and a disabled library check stop
the run. Use a fresh stage from a clean commit. Never replace the signatures
in an existing stage or give the disposable user signing credentials.

A [separate staging failure](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8253876589)
left framework links unreadable to the second account. The copy now gives
the test account read and search access to the sealed products, including
those links. Build logs stay private. Cleanup makes only directories in the
rejected copy writable and never follows links to change the target.

### Running the protected tests

Use the same staged entry point and pinned source described below. One
invocation now runs 31 component methods first and 12 UI cases next
in separate Xcode sessions. Both use the identical sealed products, toolchain,
account lock and shared one-hour test budget. The second host starts only
after the first succeeds and the script rechecks that the test desktop is
active, unlocked and denied access to the owner home. A macOS request to
enable UI Automation still requires the test user. No credentials are stored
and the script never retries a failed launch.

Under the unique run directory, inspect `receipt.json` and the `components/`
and `ui/` subdirectories for the sessions that ran. Each has its own
`xcodebuild.log` and, when Xcode produces it, `native.xcresult`. The script
attempts to preserve both structured reports even if the command fails.
Success requires all 43 named methods exactly once, no failures, expected
failures or skips, and consistent summary counts. Xcode counts each of the
five parameterized methods once. The checkpoint separately checks all
13 input combinations by value and result. The order can vary.

On [5a09f712](https://github.com/Joncallim/mostlytext/commit/5a09f71213ae4023ea9082d13dc0306c02fbef5a)
Xcode passed 31 component methods. The previous list expected 21 and
correctly stopped before the UI host on that mismatch. Ten more methods
belong to the same suite through an extension in
`ExternalFileControllerCompositionTests.swift`. The fixture manifest
now includes that file alongside the occupancy tests and their idle
measurement support. Keep the original checkpoint failure separate from
any subsequent complete run.

The [mixed-session stall](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-7490745639)
and [separate UI result](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-7491139915)
motivate this change. [Delayed macOS authentication](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-7220120192)
remains a separate failure path. Recheck cold startup with a fresh protected
stage and preserve the first result. This is a local development build.
The final signed release candidate, full critical UI matrix and manual
checks remain separate.

Six mounted test fixtures also disable window ordering animations before
showing the window. This applies the fix for [documented headless worker
exhaustion](https://github.com/Joncallim/mostlytext/issues/15#issuecomment-6597383657).
It leaves production animations and test timing thresholds unchanged. The
extended-session WebKit comparison and retired process counts remain open.

## Historical owner summary · 16 November 2026

The owner has deferred this checkpoint until an explicit later resumption. No
desktop switch, unlock or app launch is requested now. The single entry point
`MacDown2/scripts/native-editor-checkpoint.py` prepares a clean, exact-commit
Release test build, stages its test products and source/fixture hashes in an
owner-controlled read-only location, and later refuses execution unless the
disposable test account is the active unlocked desktop. It retains the first
test log and result bundle. The build is a local unsigned test product, not a
signed/notarized V1 candidate.

## Entry point and identity

From the owner checkout, `python3 MacDown2/scripts/native-editor-checkpoint.py
plan --sha <full-final-commit>` is read-only. On resumption only, `prepare
--sha <full-final-commit>` runs ordinary compliance, formatting, linting,
XcodeGen, the locked-package check and an optimized Release build for testing.
It refuses a dirty or different source checkout, records the exact hashes of
the external-file and editor UI test sources, copies the complete test products
to `/Applications/MostlyTextEditorCheckpoint-<first-12-source-digits>`, verifies
the copy, writes `binding.json`, and removes its temporary build directory. It
prints `STAGED_NO_LAUNCH`. It never starts the app in this phase.

When the test desktop is later active, run the *same staged script* as UID 502:
`python3 /Applications/MostlyTextEditorCheckpoint-<first-12-source-digits>/checkpoint.py
accept --sha <full-final-commit>`. It checks the console, unlocked session,
owner-home denial, stage ownership, product hashes and fixture binding before
running the selected app and UI suites with the same selected Xcode. It reads
the structured result tree and requires passed cases in every selected suite
before reporting automated success. Its unique receipt directory is under
the test account's `~/Library/Logs/MostlyTextEditorCheckpoint/<commit>/`.
Failed runs remain there for review; a repeat creates a separate directory.
No source or owner-home path is used by the test account's test command.

The final commit cannot be filled in until the integrated PR is frozen or
merged. The entry point requires the full 40-character value and records the
test products and exact fixture hashes at preparation. Existing #18 first
timing failures and the unresolved #19 trigger remain separate evidence; this
checkpoint does not overwrite their receipts.

## What the later run can and cannot resolve

The selected suites cover editing, composition, tab/close behavior,
external-file conflict and file-controller regressions in one pinned product.
The deferred manual matrix must observe text, disk bytes, selection/scroll,
save/close outcomes, and conflict state for clean in-place and atomic changes,
dirty conflicts, Keep Mine and Use Disk, deletion, moves, formatter storms,
debounce/close, and failed/unstable resolution. A whole-process idle-wakeup
and multi-window descriptor/task trace with a positive external-change control
is still needed for #12. For #18, a real Release input-to-visible-paint timing
run must include the first edit and all specified positions/IME/undo/viewport
cases; the prior over-50-ms first failures stay failures. For #19, only a new
historical-trigger lead justifies a fresh mounted replay; a clean retry does
not prove root cause. None of these is silently marked accepted by a green
automated suite.

The exact signed/notarized V1 candidate remains a separate release gate. The
Apple agreement and issue #14 rights/source decisions are outside this
checkpoint. This local development stage does not qualify as a formal candidate.

## Consolidated owner actions when explicitly resumed

1. Sign in to and unlock the disposable `mostlytexttest` desktop, leaving it
   active for the protected run. No credential is needed in chat.
2. Observe the specified interaction, paint and whole-process idle cases on
   the pinned product, with Codex collecting the receipts and reporting actual
   failures. Only genuinely visual or manual judgments need owner input.

Codex can prepare the pinned build, fixture manifest, automated suites and
receipt paths after resumption; no further owner action is requested for them.
