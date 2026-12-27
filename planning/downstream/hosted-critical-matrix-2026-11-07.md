# Execute the complete retained UI-test inventory on disposable Macs

## Owner summary

The inventory covers 38 original UI methods across 12 files. Check
every retained method on a disposable macOS runner. Leave the owner's
desktop and the protected test desktop untouched.
First prove the SDK's actual test enumeration, then execute bounded serial
batches with exact individual case identities. A failure remains evidence and
must be diagnosed before a materially corrected attempt. No compilation-only,
skipped, expected-failure or source-declaration result is a native pass.

## Selecting a heading from the keyboard · 27 December 2026

[The first Outline test on `2973749e`](https://github.com/Joncallim/mostlytext/actions/runs/52072103213/job/161009103469)
hid the sidebar, brought it back, moved down and pressed Return. Foundation
raised `NSInvalidArgumentException` at line 104 before the test could check
the selection. The [first result](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8116221398)
remains a failure. It gives no verdict on the jump itself.

The test now compares the existence flag with `YES` before checking the
label or value. Foundation rejected the old format in isolation. The revised
one matched exactly three of the eight combinations of presence, matching
label and matching value. A missing element never passed. Keep the five-second
deadline, all keyboard events and all three required observations. The status
must show “8 selected” for `# Second` and “Ln 4, Col 1”. The complete editor
text must still match the original Markdown.

The source inventory changes only the hash of the reviewed test file.
All 38 original methods, the supplemental case and the fixed batches stay
in place. Require a fresh B09 result from the actual app for this change.

## External file change during a pending accent · 27 December 2026

A person typing an accent must be able to finish it even when another
program saves the file. The original B02 test expected an immediate reload
that erased the accent. [The December input decision](../epic-18-implementation.md#active-composition-during-external-changes-mostlytext-12-and-19)
requires waiting for the user to finish. This updates the assertion in
`testAnExternalReloadDuringAnOpenCompositionIsNotReverted` only. It keeps
the same test identity, the other two keyboard cases and the fixed batches.

[The first run](https://github.com/Joncallim/mostlytext/actions/runs/52072103213/job/161009103388)
on `2973749e` passed real typing and Copy as SVG. After Option-E and an
atomic replacement, line 91 saw `start`, a newline and the pending accent.
It failed after waiting for disk text. XCTest then reported an assertion
in teardown and restarted. The driver rejected the incomplete case. The
other two keyboard cases did not run. Keep the [first result and archive
digest](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8114730678)
separate from results on the revised source.

The keyboard test now protects both outcomes in one open document.

1. Observe the pending accent across the write. Backspace cancels it.
   Require the complete first replacement without a conflict.
2. Start a new accent at the preserved insertion point, six characters
   into the reloaded line. Write a second version. Check that no conflict
   appears before commit. Typing e must produce the accented character
   in the first version, show a conflict and leave the second version on disk.
3. Choose Use Disk, require the complete second version and a dismissed
   banner, then type a plain e. No previous source may return. Compare
   the file bytes after each change.

The ten-second observation window watches for a lost accent.
Each transition needs its own positive result. The mounted
`compositionRechecksCurrentBytesAfterAnExternalChange` and
`pendingReloadAfterAccentBackspace` tests confirm an actual disk read
while composing. The first uses an explicit commit or empty mark.
The second sends Backspace. The UI test uses real keyboard input.

### Cancelling an accent with Backspace

The [next hosted run](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8116669932)
on `b9ddb7ae` exposed a product defect. The accent stayed visible during
the write. After Backspace, the recording showed the original six
characters, local edits and an external conflict. Line 93 failed waiting
for the clean reload. The runner rejected the incomplete case. It did
not reach the commit and Use Disk assertions. Keep both first failures.

A separate test on a disposable Mac observed one redundant write of the
original text when cancelling at the caret. The revision advanced from
2 to 3. The mounted file controller marked the file dirty and then showed
a conflict, with Undo enabled or disabled. The file changed twice. A
silent watcher left the pending read to discover the second version.
Removing an actual selection still needed to publish its deletion.

Backspace can trigger several callbacks. Keep Undo, line tracking and
gutter updates active. Wait until the key event returns to reconcile
the bytes in the same editor. A changed storage generation retires the
pending delete. If the replacement already agrees with the binding,
remember that agreement immediately. In a separate test, changing both
to `X` during the change notification and typing `!` before the next
render previously lost that first key. The test checks the resulting
`!X` and Undo. The order of the native callbacks is still unknown.

No hosted keyboard steps or deadlines changed in the application repair.
Require a complete run of B02 from the integrated revision. See the
[paired native checks](evidence/redo-recovery-2026-12-24/README.md).

## Baseline, readiness and hold

Prepare from combined sourceed96eb6421d8094d672a546f0d1afa5f73d085d4. Its PR124
qualification is running; source integration is NOT established. An explicit
unresolved qualification anchor must refuse before environment/receipt access.
Do not activate until PR124 has every stated current gate, verified actual
merge/parents/tree and current-main intake. Keep all old failures/receipts tied
to their original source. The separate held licence check is not part of these
38 root methods. Six additional required behaviors remain separate.

Current source confirms -UITesting selects a fresh UUID defaults suite per
process and generated private session/recovery paths. All retained UI methods
use that existing mode; no XCTSkip/withKnownIssue waiver appears in their source.
Root launch-account/UITestIsolated/Release rejection safeguards stay untouched.
No owner UID spoofing, CORTANA runtime, local app build/registration, TCC change,
private signing key, installed migration or exact signed-artifact claim.

## First slice: actual discovery feasibility

Do not guess an undocumented enumeration JSON schema and fan that guess out to
many jobs. The installed SDK's primary xcodebuild help documents -enumerate-tests
(without executing tests), flat/hierarchical style, json format and an explicit
output path. On ONE admitted fresh hosted macOS26 machine:

1. Guard the exact existing hosted root, trusted repository/event, nonroot runner
   account/home, absence of protected homes/volume and empty product data/domain.
2. Prepare the existing exact benign control and ordinary Debug root build with
   pinned packages, real build settings and xctestrun app/runner/test paths.
3. Require the real private typing/button positive before app-related discovery;
   record actual console/display/US input facts. No inferred input admission.
4. Enumerate only MacDown2UITests with the real SDK, retaining complete raw JSON,
   command/normal status and source/generated/compiled-test fingerprints. Never
   call root UI test execution in this discovery-only slice.
5. Independently inspect the actual schema and exact discovered IDs against the
   canonical38-method manifest before implementing the batch result reader.

A missing, malformed, extra, duplicate or absent method is an unqualified first
outcome; preserve it. Do not flatten arbitrary strings into case names or equate
symbols/source declarations with runtime enumeration. No timeout/retry trick.

## Batch ownership and data flow after discovery

After the real schema is known and source-reconciled, partition the sorted
canonical case IDs into ten fixed batches of at most4. The manifest's frozen
behavior-ID digest, current source hashes/replacements and six absent-source
journeys remain enforced by the existing validator. No arbitrary caller-supplied
method, app path or omitted failing row is accepted.

Each batch uses a separate disposable hosted Mac, one locked Debug build and
one genuine private positive. Execute its original methods serially, each in
its own exact xcodebuild selection/result bundle with existing120s per-case and
600s owned command ceilings. Keep the40minute job ceiling. No parallel root
app instances or shared batch-defaults reset. Existing -UITesting owns its fresh
per-launch suite/session; verify real teardown between cases rather than erasing
unknown preferences or files. No process-name/global cleanup.

Retain exact source/pins/generated files, intentional Debug flags, actual target
binding and downloaded compiled test bytes. Record each requested/actual case,
summary counts, owned process outcome, complete logs and xcresult. Use the same
strict actual passed-case check as the existing original controller. At most4
methods share one host; the complete matrix aggregates exact individual IDs,
not totals alone. Discovery and execution source must match.

## Failure and lifetime model

Every original failure/zero-case/skip/expected failure/timeout/cancellation makes
that batch unqualified. Preserve its first artifacts before diagnosis. Later
cases may continue only after known owned processes/products/source are verified
and the app is actually stopped; if cleanup or identity is uncertain, record the
remaining rows NOT_RUN and stop that batch. Other independent batches do not
cancel one another. The final matrix requires all38 actual passes, not a green
subset or a retry substituted for the first failure. Keep OS WebContent/process
retention separate from application-termination claims.

No new product state, async pipeline, parser, rendering/network authority,
persistence semantics, string/dependency/pin change or test launch flag is
introduced. All real app/native work is MainActor/framework-owned on the admitted
host; local verification is source/AST/type-check/admission controls only.

## Verification and completion

Architecture precedes implementation. First prepare an explicitly held
one-machine discovery workflow, test host-before-receipt/optimized/unresolved
anchor refusals with intercepted operations (no actual receipt/command), and
verify full source/compiled-input binding. Intake actual qualified main before
activation; preserve its first real discovery outcome. Then write the actual
schema/batch decision before implementation and execute every batch once.

Require complete current checks/reviews/source/trees and expected-head merge
before issue updates. Record bounded current Debug engineering results in #5
and delegated findings under canonical owning issues; audit the whole issue set
immediately after each metadata mutation. The38-method result does not alone
close #5/#8: the six additional journeys, repeated final verification, normal
Release/full manual and artifact-sensitive requirements remain. Ordinary Debug
hooks do not substitute for the protected account lane or exact final app.

## Bootstrap reuse decision before discovery implementation

Reuse the UNCHANGED existing original-focus controller rather than duplicating
its compiled-input/host/positive/result/configuration machinery. The first
slice therefore runs its genuine private positive AND its one previously
qualified original formatting-focus case before enumeration. This supersedes
the earlier instruction to execute no root method in the discovery slice:
exactly that bootstrap method is an explicit additional guard, not a38-method
pass. The complete batch matrix still does not execute in this slice.

A small wrapper sets the qualified-main anchor, records its own workflow and
source inputs before execution, checks host admission BEFORE its own receipt
read, and binds a distinct discovery contract. After the bootstrap actually
passes, persist an overall unqualified state BEFORE calling the documented SDK
enumeration under the existing owned600s command. Preserve complete raw JSON,
command/status and original compiled/source bytes; verify unchanged inputs and
actual app/test executables afterward. Mark only raw enumeration capture as
completed, with schema/IDs explicitly requiring independent review. Never set
an all38-executed/passed field from capture or source counts.

The actual discovered schema/ID comparison is a decision output of this first
slice and precedes batch-parser implementation. A valid JSON response is not
proof of38methods; a bootstrap pass is only its exact original case. Retain
failure/zero-case/timeout/source-drift outcomes and do not fan a guessed schema
out to ten hosted jobs. Source-only held/optimized/host-before-receipt controls
must run without opening a receipt or executing an ancestry/native command.

The prepared wrapper retains an explicit overall_discovery_capture_passed=false
from preparation, independent of the reused bootstrap's legacy passed field.
Only complete raw capture plus after-input/signature checks may set that flag;
unknown schema/IDs remain explicitly unreviewed and all38_cases_executed=false.
Refuse any previously attempted root before another bootstrap or SDK operation.
Source/AST/YAML/diff and3 actual admission controls pass locally; root product,
original UI tests, project and pins stay byte-identical to prepareded96. No new
native discovery,38-case execution, main intake or source publication occurred.

## Activation and first-run trigger decision

Actual PR124 merge aff49a5eb4b7bb111ce949daef66b0b41ddfb274 is now incorporated.
Its tree75af2efa matches the fully qualified synthetic candidate; all required
first native outcomes and complete CI pass. Original failures remain evidence.
Use that exact actual main as the discovery ancestry anchor.

A new dispatch-only workflow may not be discoverable before it reaches the
repository default branch. Avoid merging unexecuted infrastructure merely to
register it: admit the first run from a same-repository pull request changing
only the fixed discovery script/test/workflow, alongside explicit dispatch.
Retain contents-read permission, no persisted credentials, exact repository and
same-head-repository job guards, fresh disposable-host admission and all owned
limits. No untrusted fork receives native execution. This changes the trigger,
not the raw-capture contract or any original app/test bytes. Preserve the first
complete outcome before deciding SDK schema or implementing the batch reader.

## Observed SDK schema and batch decision before code

First discovery42347455097 at5307 passes and is independently verified against
all1611source/24pins/7generated/actual compiled-test/result bindings. Actual
SDK717 enabled functions include679app and exactly38UI despite the filter.
The preserved JSON schema and exact38-ID equality are recorded in the adjacent
evidence packet before parser or batch implementation. PR126 merges as210f46b7
with reviewed tree38f6a12c and unchanged product/bootstrap source.

Use only observed root errors/values, single MacDown2 testPlan, disabledTests
and enabledTests identifier records. Require no errors/disabled/duplicate IDs,
exact expected38 UI identifiers and explicit separation of the679 other-target
functions. Normalise only each UI method's observed terminal empty parentheses.
Reject other schemas, suffixes, missing/extra/disabled UI IDs or source drift.
Record actual raw SHA256; enumeration never supplies execution verdicts.

The fixed source-bound plan partitions the exact sorted38 IDs into ten batches
of at most four, with ten fresh disposable VMs and fail-fast disabled. Preserve
original methods byte-for-byte. Reuse the unchanged original-focus preparation
and literal compiled-target/owned-command checks in a separate private fixed
batch controller, rather than changing a qualified existing controller. Its
prepare stage may reuse the base preparation only; bind all added plan/parser/
script/test/workflow/raw-calibration inputs before the first positive. No
receipt may be retargeted to a second selected case or previously attempted root.

Each batch has one genuine typing/button positive before any root case, actual
GUI/US-input checks, and a predeclared NOT_RUN row for every fixed case. Execute
serially, one exact original method and distinct result/owned directory at a
time, retaining the120second case/600second owned/40minute job limits. Require
actual selected-case log identity and exact1pass/0fail/0skip/0expected for a
pass. A genuine one-case assertion failure (owned65, actual1failed) remains
failed; after verified unchanged source/products/test/xctestruns and clean
ownership it may be followed by later independent cases. Wrong/zero/multiple/
skipped/expected cases, timeout/cancel, unowned outcomes, source/product drift
or any requested forced app cleanup stop the batch; later cases stay NOT_RUN
with an explicit reason. Never treat a partial batch or number38 as a full pass.

Verify source/generated/test-binary/xctestrun/signature identities before and
after every case, including failed cases, and preserve all raw xcresults/logs/
owned outputs. The aggregate must cover each exact original ID once with its
actual verdict and no omitted/extra/retargeted case. No unchanged failure retry
or weakened assertion/deadline/positive. Follow any real failure with actual
AX/xcresult diagnosis and canonical-issue ownership. Even a38-case pass leaves
the six additional/repeated/final candidate and account/artifact gates distinct.

## Batch source verification before first publication

The fixed parser passes six actual-corpus controls: preserved SDK bytes and all
ten partitions; missing/duplicate/extra/disabled IDs; changed target/suffix;
errors/unknown schema/duplicate JSON keys; wrong expected set/batch; and real
plan omission/duplication/reordering/retargeting. Every restoration recovers the
same exact38 set. It binds the actual source, raw path/SHA and qualified main.

Eight batch admission/outcome controls pass: actual host-before-ancestry/plan/
receipt ordering with a removed-guard intercepted-read counterexample; held and
optimized refusal; attempted/retargeted receipt refusal before product/native
commands; actual retained before-fix geometry failure versus after-fix pass;
zero/multiple/skipped/expected/boolean counts; wrong/repeated/restarted case;
and timeout/cancel/forced-cleanup/mismatched-exit refusal. These use the actual
retained raw native receipts/logs for their positive/failure examples, with
explicit counterexamples, not a fabricated happy-path schema. The attempt flag
is frozen before source/product/positive commands, including pre-positive errors.

Existing three public admission and nine inventory controls also pass. Python
AST, workflow YAML, every workflow script reference/fixed batch argument, original
limits, fresh source Compliance and diff checks pass. Initial local generation-
needle and stale copied workflow-reference mistakes were caught/corrected before
publication; no failed invocation is claimed as passing. All product/original
UI tests, existing bootstrap/preparer/private control sources, project and pins
remain byte-identical to actual main210f. This is source/controller verification;
all ten first batch outcomes and exact per-case independent review remain pending.

## First full matrix and correction decision before assembly

First ec2d run42350228707 is independently verified as35 original passes, one
actual FirstRun line61 failure followed by a framework restart, and two NOT_RUN
rows after that uncertainty; all ten genuine positives pass. Complete first
receipts/logs/actual summaries and scoped bindings are retained in the adjacent
packet. Failed-case after-source proof is absent, not repaired by final metadata.
Four actual guard-test corpus files were missing from the receipt hash map;
record the gap explicitly rather than claiming complete data capture.

The next candidate assembles actual current maincc1cd1e6 and real local #17
unit5ee49b2c as a merge parent. The unit's architecture and actual first failure/
filesystem counterexamples precede its three-line product correction. It reuses
the same regular-file admission for Welcome and pending restore, preserving raw
queues and all original methods/assertions/deadlines/guards. Historical runtime
queue contents remain unknown. Full current CI and all affected native gates
are required; continuing failure needs fresh diagnosis, never an unchanged retry.

Fix the guard-data binding at the same time: one explicit GUARD_CORPUS mapping
in the private batch controller defines the two actual pass/failure receipt/log
pairs. Both the admission tests and producer inventory consume that mapping;
preparation requires every listed corpus file to be tracked and hashes it before
the positive, with normal after-source verification. This prevents the same
fixture-name drift from reappearing. No result threshold, original case, limit
or positive is removed. Preserve the entire first source before another push.

## Corrected candidate source review

Before publishing the corrected source, all eight batch, six SDK, nine inventory
and three public admission controls pass. Full format check reports 0/1489 files;
strict lint reports zero violations in all1489. Fresh source compliance reports
zero unverified items. AST, workflow YAML, four tracked corpus inputs, exact
AppDelegate SHA c458fa43dec076ccd807ae68313883861c25e91f82b115e3be3d302a4929591d,
current-main cc1cd1e6 and unit5ee49b2c ancestry, sole product-file scope and diff
checks pass. The initial local YAML reader lacked PyYAML; the installed Ruby
Psych parser succeeds without changing the workflow. The literal filesystem
controls are14/14 after versus6 failures before; they are not native acceptance.
Freeze the published source through its first complete CI and native outcomes.
