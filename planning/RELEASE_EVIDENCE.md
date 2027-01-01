# macOS 1.0 release-evidence ledger

## Private build 10 · 1 January 2027

**Hold build 10.** [Pressing Return in Insert Snippet](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8274358579)
can leave an unsaved document unchanged, move the caret to the end and
remove Undo for an earlier edit. Clicking the same choice inserted the
snippet. The original file on disk stayed intact. Keep this failure with
its build. [Switching line wrapping](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8274791076)
can also move the selected text off screen. During investigation a Release
build reproduced the same loss of Undo on Return in Replace. Verify both
fields, composition, Undo and the visible selection on the next signed app.

The [owner amendment](RELEASE_HARDENING.md)
supersedes the earlier timing and review instructions below. The
[524.750 ms full highlight](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8241869805)
missed 500 ms and is within the 550 ms release allowance. The viewport
allowance is 8.8 ms. Keep the measurements and the separate
[1.0.1 edit-to-visible target](https://github.com/Joncallim/mostlytext/issues/18).
A present-day hang, incorrect colour or lost edit blocks 1.0.

The owner ended the historical investigations into
[UI runner startup](https://github.com/Joncallim/mostlytext/issues/5),
[the local WebKit hang](https://github.com/Joncallim/mostlytext/issues/15)
and [the parser trigger and its reconstruction](https://github.com/Joncallim/mostlytext/issues/19).
All three causes remain unknown. Keep current protected UI execution,
sustained Preview and export, helper exit and mounted editor safety in scope.
Finish visible polish and practical keyboard and VoiceOver walkthroughs,
including one shipped non-English language. The owner waived native-speaker
signoff. Retain translation consistency, layout checks and the language freeze.

| Private check | Evidence for [7f335c27](https://github.com/Joncallim/mostlytext/commit/7f335c27eae0f056862ab03b1692f83b077ba680) |
|---|---|
| Installation and update | Apple accepted the [app and disk image](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-8272557880). [Clean installation, second-user access, cold command line and the signed update from build 9](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-8273210175) passed. |
| State and files | [Development migration, refusal and retry, and selective import](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-8273648365) preserved the tested state. [Save As after migration](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8273724129) preserved the cancelled destinations. |
| Editing | [Find and the 100-selection edit](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8274358579), [Save and Undo, discontiguous selections and Quick Open](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8274989874), and [commands and text filters](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-8273972830) passed their exercised cases. The snippet and wrapping failures remain separate. |
| Rendering | [Math bases and exponents](https://github.com/Joncallim/mostlytext/issues/9#issuecomment-8274636436) survived the exercised edit and export sequence. [Diagram and one-hour export checks](https://github.com/Joncallim/mostlytext/issues/11#issuecomment-8274831103) preserved the output and the observed helpers exited. |
| Finder and appearance | [All five Quick Look suffixes](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-8273718759) and the [installed artwork and appearance checks](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-8275036376) have private evidence. |
| Notices | [Revision 12 and the installed English licence texts](https://github.com/Joncallim/mostlytext/issues/14#issuecomment-8272011349) matched. The [temporary Mermaid decision](https://github.com/Joncallim/mostlytext/issues/14#issuecomment-8272265479) covers the recorded bytes through 31 January 2027 UTC. |

When [Go to Line on build 10](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8278971115)
selected line 299, a later accessibility read could displace the
insertion and leave the gutter at 311. On a return jump, the glyph
could fit while the accessible insertion was partly clipped. The
[development checks](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8280504232) cover both orders, a newer scroll, Undo
and Redo. They leave the existing measurement limits intact. On the
replacement signed app, restore three tabs and repeat the first and
return jumps in the French split view. Inspect the numbers and both
panes before reading the line with VoiceOver.

Opening [saved HTML in build 10](https://github.com/Joncallim/mostlytext/issues/13#issuecomment-8277430014)
could make a web connection without sending any HTTP data. The
[development repair](https://github.com/Joncallim/mostlytext/issues/13#issuecomment-8278533423)
kept three listeners at two control connections each. A [keyboard
walkthrough](https://github.com/Joncallim/mostlytext/issues/13#issuecomment-8280113988) also reached the local heading and returned
focus to the editor. Repeat with the signed replacement, monitoring
connections from opening through quit. Cover clicks, Tab and Return,
permitted local assets, a denied sibling and revocation after reopening.

The [return from Finder](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8280974836)
can leave the old command target empty even with focus back in the
document. Refresh it when activation completes. The ordinary development
app kept the chosen snippet across a switch, applied it on Return and
restored the earlier edit and original bytes with two Undo steps.
Keep [the hosted setup failure](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8280716061)
separate from the installed failure. Repeat the keyboard journey
with the replacement signed app, including composition, a panel left
open and a settings window that must keep document commands disabled.

A [sidebar resize](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8281233967) could then push a visible insertion off
screen. The mounted test failed before the change. The regular development
build kept line 299 visible across the sidebar and split changes. Typing
immediately during the change still edited the chosen line. Undo restored
all original bytes. On the signed replacement repeat this at both widths
and check that scrolling away takes priority.

The [hosted UI inventory](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8280279760)
passed all 38 original app cases and ten focus controls at
[ae1251f7](https://github.com/Joncallim/mostlytext/commit/ae1251f7326f6dca61f11f30355cbe12f0e6569c).
On build 10 a drag near the edge of a sidebar row could select the row
instead of moving a file. Repeat the move and save on signed bytes.
Keep the protected Release run separate from this Debug result.

The initial roadmap table below records earlier attempts. For the current
position on export, external files and math, use these results together
with the table above.

- E12 completed [nine Release PDF checks](https://github.com/Joncallim/mostlytext/actions/runs/42440443112).
  The installed app also exercised [embedded images and refusal paths](https://github.com/Joncallim/mostlytext/issues/11#issuecomment-8277556253).
  A fragment with no exported anchor gave no usable PDF destination.
  Verify real HTML and PDF output on the candidate.
- E18 executed [six file cases and a reload during composition](https://github.com/Joncallim/mostlytext/actions/runs/42350228707).
  [Build 10 reload and conflict checks](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8277156306)
  and [three-window observations](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8277245429)
  add private evidence. Process counts cannot tell us how many Swift
  tasks ran. The exact candidate still needs the file matrix.
- E19 has [installed math visuals and exports](https://github.com/Joncallim/mostlytext/issues/9#issuecomment-8274636436).
  Check the base and exponent again beside text and diagrams in the
  final app, in Preview and in both exports.

Use the [two-candidate sequence](RELEASE_SEQUENCE.md). Reuse only evidence
whose relevant inputs and configuration remain identical. Recheck affected
behaviour after repairs and verify the final signed distribution after the
language freeze. Public promotion requires separate approval.

## Release scope approved on 22 December 2026

The owner moved the 50 ms target for an edit to appear in the right colour on
roughly 1 MiB of Markdown to [1.0.1](https://github.com/Joncallim/mostlytext/issues/18).
For 1.0 we still measure from input through the displayed result. Lost input,
incorrect or stale styling, freezes and significant editing delays still stop
release. Keep the 500 ms full highlight, 8 ms synchronous viewport work and
separate [100-caret check](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-7933836092).
There is no new speed claim. This decision supersedes the placement of the
incremental target in the older entries below.

The [Release measurements](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7933468578)
on `d9d3599` show four misses in ten edits. Starting and ending word edits
took 144.536 and 67.850 ms. Unicode and CRLF replacement took 50.794 and
55.030 ms. The four movement and undo/redo controls passed. The first miss
included a 134.848 ms wait to return to the main actor. Its exact cause is
open. Keep the original clock, comparison with fresh highlighting, input
composition and lifecycle cases in the candidate record.

The [subsequent Release run](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7976668319)
missed 50 ms in all ten edits, with correct final colour in each case.
Both data sets remain part of the record. In the [23 December editor run](downstream/evidence/live-preview-2026-12-23/README.md),
eight of ten missed 50 ms. The longest synchronous publication in the
separate trace was 7.597 ms. In two launches of the combined ordinary
app, each of six heading edits per launch restored the expected pixels.
Colour could still take 1.509 seconds to return over the virtual display.
Keep the delay visible at candidate review.

### Long Markdown edits · 30 December 2026

[Build 9](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8203073075)
showed a multi-second gap between new text and restored colour on some
structural changes. [The range comparison](downstream/markdown-inline-ranges.md)
measures full parser snapshots before and after removing repeated copies
when collecting inline Markdown ranges. All nine comparisons preserved the
trees, ranges and sampled captures. This does not establish the cause of
the historical read abort in #19.

The [development display comparison](downstream/markdown-inline-ranges.md#what-was-visible-in-the-editor)
found all five colour returns earlier. One large edit still took 1.78 s to
regain colour, and readmission took about 4.2 s including the two-second
delay. A stale painted paragraph at the limit led to a bounded redraw
after retirement, including when a composition ends by conversion.
Keep the original display misses and repeat input through visible colour
on the next signed candidate.

### Editing and external files · 27 December 2026

In the [unwrapped editor measurements](downstream/evidence/hidden-editor-2026-12-24/position-and-layout.md#input-through-the-displayed-frame),
all ten displayed changes had the expected colour. Seven missed 50 ms.
Deleting at the start took 131.138 ms from input through the displayed
frame. This measurement preceded the marked Backspace change. It keeps
the 1.0.1 target open.

The [mounted file and keyboard checks](downstream/evidence/redo-recovery-2026-12-24/README.md)
reproduced a false conflict after cancelling an accent. With the fix,
a clean file loaded the latest external edit. Deleting selected text
still protected the local edit. The held parser tests also exercised
file replacement and window closure. The original parser crash remains
unexplained. Keep the [hosted UI checks](downstream/hosted-critical-matrix-2026-11-07.md)
and the signed application checks separate from these tests.

| Shared work | Evidence and remaining work as of 23 December |
|---|---|
| Editing and files | [The redraw record](downstream/evidence/live-preview-2026-12-23/README.md) separates the active insertion, actual displayed paragraphs and preview from pure parse timings. [Conflict and composition](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-7950235887) and [restored split view](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-7978199184) have engineering controls. Repeat the complete file matrix on the private candidate. |
| Preview, export and Finder | Keep the [first cold Finder miss](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-7932665884) and [installed results](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-7952069445). The [fresh and prolonged WebKit comparison](https://github.com/Joncallim/mostlytext/issues/15#issuecomment-7955066517) on the same Debug app supports deferring machine diagnosis. Recheck live math, technical diagrams, local permissions, page boundaries and helper retirement on the private candidate. |
| Language and accessibility | [Catalog and compiled text checks](https://github.com/Joncallim/mostlytext/pull/487) cover the listed inputs. Check visible layout, keyboard and VoiceOver in the app. Fluent review and the final freeze follow private verification. |
| Installation and updates | The owner recovered the same public key. The [private upgrade from 6 to 7](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-7975223995) verified signed feed, signed archive, relaunch, file manifest and representative state. Keep the [separate migration defect and retry](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-7976914086). Repeat on the release baselines. No public update was deployed. |
| Licences | The [private compliance handoff](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-7963699846) indexes ten checks and 29 public objects. Verify the final signed distribution against all ten, including the installed notices and actual promoted bytes. |
| Final review | A second review checked [two sets of 38 UI obligations and 21 component cases](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-7977272796). Only machine-specific startup diagnosis is deferred here. Preserve first failures, run the protected checkpoint, repeat complete suites and close all release-relevant P0–P2 defects. |

Use [the working index](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-7939629588)
to update dependent records after their requirements pass. Follow the
[two-candidate sequence](RELEASE_SEQUENCE.md) and rerun all affected proofs.
Public promotion still needs separate approval.

### Filtering a scrolled list · 30 December 2026

[Private build 9](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8203846297)
could open an offscreen file or insert a hidden snippet after filtering.
The [picker regression and installed checks](downstream/picker-filter-visibility.md)
also cover the command palette. A signed rerun is still required.

### Verifying the ordinary export panels

The [first dispatch on 3134dad2](https://github.com/Joncallim/mostlytext/actions/runs/51011336021)
refused the older product pin before opening the app. The workflow pins the
reviewed `MacDown2` tree at `3134dad2` for the menu, cancellation and saved
HTML/PDF paths. For a newer reviewed revision of main, first verify the commit
and take the full tree ID from `git rev-parse <reviewed-commit>:MacDown2`.
Pass that value as `reviewed_product_tree` on a main dispatch. Pull requests
cannot choose a different pin. The event revision, committed tree, clean
product inputs and retained receipt must agree at each step. A changed tree
requires review. The hosted test does not qualify a signed installer.

### Opening one very tall paragraph · 30 December 2026

[Private build 9](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8203073075)
needed about 13 seconds for both panes of one 53,000-line paragraph
to appear together. With [the revised layout](downstream/literal-preview-layout.md)
the same top section appeared after 2.31 seconds in the combined
development app. Each figure is one sampled observation in a populated
guest, including the opening request and screen transport. The visible
text in the compared areas matched pixel for pixel. Keep the original
delay and repeat on the next signed candidate. This comparison does
not measure typing or highlighting latency.

> Backlog cutover, 3 November 2026: the 17 open engineering issues now live in
> `Joncallim/mostlytext`; [the transfer map](ISSUE_TRANSFER_MAP.md) resolves old
> numbers used by the historical evidence below. Source integration of the frozen
> app icon is tracked in MostlyText #16/#7. Existing native/artifact receipts
> remain bound to their original candidate and do not qualify the new icon build.


> Status: **controlled pre-release reopening (2026-09-21)** — E22 (#112) and E23 (#113) are approved before 1.0, public identity is being re-frozen, and the complete closed-epic audit (#115) is now a hard release gate. Historical rows below retain the evidence state recorded when each epic closed, but no `accepted with residual debt`, `unverified`, `environment blocked`, or equivalent release-required item is allowed to survive #115 into the production RC. E15's placeholder icon and live VoiceOver/visual pass are therefore mandatory closure items, not waivers.
>
> This is not another epic and it is not a substitute for individual epic test records. It is the owner-readable cross-product ledger required by `planning/RELEASE_HARDENING.md` so a closed issue is never mistaken for proof that the exact release application has been validated end-to-end.

## Editor and external-file engineering checkpoint — 18 November 2026

[PR #296](https://github.com/Joncallim/mostlytext/pull/296) first measured
product source `760850de4237b7ed54ca4be6f5e0643915bcf9d1`. It bounds the UTF-16 reads
in the large-document height estimator and compares whole-process wakeups
across three *same* windows with their file watchers bound, unbound and
rebound. The estimator's 96-case differential corpus has identical before/after
output (SHA-256 `9cdc123df6d8bf5a5d5acd7aef901cb74f1fe262763d2255c2c48a89f4016b05`);
on a 1,049,824-unit source, repeated isolated scans fell from about 5.3 ms
to 3.2 ms. This optimization remains linear in document size.

The preliminary hosted Debug/Release same-window controller runs
([run 44194493098](https://github.com/Joncallim/mostlytext/actions/runs/44194493098))
passed 21 selected tests in each configuration. The four-second whole-process
interrupt-wakeup counts were 52/38/39/40 for initial-bound/unbound/rebound/closed
in Debug and 52/40/39/41 in Release. Each window retained one file and one
parent watcher when bound, zero when unbound, and one each after rebinding; a
real atomic external replacement provided a positive control. These four-second
totals are too short to clear periodic idle behavior: PR #296 now records
twenty nominal one-second bins and actual monotonic elapsed time per
bound/unbound/rebound phase, stable monitor request
generations, and a positive replacement after each bound phase. That longer
control passed in both configurations on exact PR head `8234ca1a`
([run 44230712789](https://github.com/Joncallim/mostlytext/actions/runs/44230712789),
21 selected tests / four suites each). The hosted synthetic merge has parents
`c72c34ea` and `8234ca1a`. Actual elapsed-time-normalized whole-process
interrupt rates for bound/unbound/rebound were 10.277/9.741/9.718 per second in
Debug and 9.998/9.739/9.553 per second in Release. The rebound phase showed
no recurring bound-only wakeup pattern. Stable request generations, the expected
one file and one parent watcher per bound window with zero after unbind, and a
real atomic-replacement positive control after each bound phase were asserted
by the passing test. These are hosted component-process observations, not a
formal installed-app or exact signed-candidate measurement. The interactive
external-file matrix, conflict view-state fidelity and exact formal Release
candidate for [#12](https://github.com/Joncallim/mostlytext/issues/12)
remain open.

The preceding-head mounted Release measurement
([run 44203905501](https://github.com/Joncallim/mostlytext/actions/runs/44203905501))
still **fails** [#18](https://github.com/Joncallim/mostlytext/issues/18)'s
50 ms input-to-visible-highlight target: beginning word 203.7 ms, middle
78.1 ms, word boundary 84.7 ms, structural edit 61.8 ms, undo 1192.6 ms and
redo 1413.1 ms. A later Debug editor/theme check on source `80f9f5a4`
failed the unchanged two-second 130,000-paragraph height ceiling at 2.665 s.
Production source `972a9f55` reuses one bounded copy buffer across all
estimated paragraphs; the next Debug check passed the same case in 1.911 s,
with the first failure retained. The height scanner did not run between input and publication
in the instrumented delay. The detached-parser experiment moved queue entry
to 0.04 ms but left main-actor resume at 134.2 ms and first paint at 144.8 ms;
it was reverted. A later sampling probe
([run 44206487564](https://github.com/Joncallim/mostlytext/actions/runs/44206487564))
attached after the timed edit and captured only two main-thread samples in
the independent pre-edit oracle parse; it does not classify the delay. The
original mounted-editor abort trigger in [#19](https://github.com/Joncallim/mostlytext/issues/19)
also remains unresolved. None of these results closes the full editor,
external-file or release gates.

## Installed Release acceptance checkpoint — 12 November 2026

The disposable `mostlytexttest` desktop (UID 502) ran the root-owned, ad hoc
Release app staged from clean MostlyText main `201abd4a48ad7dbaad89be109bce107b45e22a15`.
The executable SHA-256 was
`501d34783c7d9bf2137213be64e13dbe07e59573dc587bdc4917d138eaa7313d`.
This is an installed **ad hoc signed local Release** evidence class, not the Developer ID signed
or notarised release candidate. The [preflight](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-6813274328)
and [benign control](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-6813610689)
passed with the separate test identity and isolated source files.

| Owner | Observed slice on this exact app | Remaining gate |
|---|---|---|
| [#5](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-6813709883) | Startup, typing/save, tab close, and one dirty external conflict-close path passed. | Full original UI matrix and final-candidate execution were not run on the test desktop. |
| [#6](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-6813852239) | 128-caret insertion/backspace/undo and bounded selection-formatting, line-ending, Go-to-Line and list-continuation cases passed. | Complete multi-cursor, IME, performance and E22 handoff criteria remain. |
| [#9](https://github.com/Joncallim/mostlytext/issues/9#issuecomment-6814112754) | **FAIL:** inline `$x^2$` and `$E=mc^2$` painted only the exponent in light and dark Preview; display exponent placement was also wrong. Exact source navigation on one inline occurrence passed. | Reproduce and correct the installed-app paint defect, then rerun visual, accessibility, offline and final-candidate checks. [Source-layer isolation](https://github.com/Joncallim/mostlytext/issues/9#issuecomment-6814723514) does not clear the failure. |
| [#11](https://github.com/Joncallim/mostlytext/issues/11#issuecomment-6814204841) | Ordinary HTML and a later fresh-directory PDF export produced readable output. Two PDF names in the original temp directory refused with `unsafePublication`. | Explain the path-specific refusal; run complete parity, budget, progress/cancellation and exact-candidate checks. |
| [#12](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-6813720712) | One dirty external-write conflict-close path preserved the on-disk writer bytes. | Full external-change matrix and performance/fidelity measurements remain. |
| [#13](https://github.com/Joncallim/mostlytext/issues/13#issuecomment-6814033630) | Saved HTML Preview showed granted local CSS/PNG; bounded outside-symlink and loopback controls did not expose their content or make an app GET. | Full hostile corpus, read races and final-candidate proof remain. |
| [#16](https://github.com/Joncallim/mostlytext/issues/16#issuecomment-6814236018) | Native window/menu/About presented MostlyText, its icon, MIT and MacDown lineage; normal Quit completed. | Finder/Open With, state migration, update channel and final visual/artifact acceptance remain. |
| [#7 / PR181](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-6814258738) | **NOT RUN:** only current main was staged; PR181's Quick Look app/extension was absent. | Stage and test the exact PR candidate after its source safety and CI gates. |
| [#4](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-6814246420) | Staged product and identity were inspected. | Ad hoc signature was rejected by Gatekeeper; signing, notarisation, migration, Sparkle and exact RC remain. |

The issue hand-offs explicitly scope these as individual observations. No original
whole-issue checkbox or release gate is closed by this checkpoint. The older
sections below retain their original candidate and historical status.

## Qualified source checkpoint — 6 November 2026

Main `6667bc9c1cb74534eafc417d921c3a37c55628b0` includes reviewed PR93–97.
The final PR97 tree is `8133121b19b6acf1b7c76e893c6161828137577a`, exactly
matching its qualified source. [Full CI42134312141](https://github.com/Joncallim/mostlytext/actions/runs/42134312141)
passes 3,670 package tests/523 suites, 654 app tests/136 suites, all four locked
Debug/Release app/mostlytext builds, app/UI compilation, metadata and pins.
The exact actual-product heading probe passes 30 tests/3 suites; its downloaded
531 source/test/manifest hashes and 24 dependency owner/revisions match the source.
The native component probe passes 46 tests/12 suites with its source/pins verified.
These hosted results are distinct from owner-observed or signed-artifact acceptance.

[PR93](https://github.com/Joncallim/mostlytext/pull/93) activates shared math in
production Preview and Export. Its additional actual-app-shell probe executes
12 tests, including real native equation actions, error/recovery presentation,
Preview-only behavior and editor remount. The first five software criteria in
#9 are checked; final visual/VoiceOver/signed-artifact criteria remain open.
[PR94](https://github.com/Joncallim/mostlytext/pull/94) removes 17 owned compiler
diagnostics with full functional CI and native component checks.
[PR95](https://github.com/Joncallim/mostlytext/pull/95) preserves byte-distinct
Unicode authored heading reservations. [PR96](https://github.com/Joncallim/mostlytext/pull/96)
qualifies bounded source-owned heading preparation; PR97 orders final heading
validation before resource-slot minting. These do not themselves activate
production TOC navigation. [Draft PR98](https://github.com/Joncallim/mostlytext/pull/98)
implements paired app activation and is undergoing native/diagram qualification.

PR96/97's five functional checks pass. GitGuardian's additional check is neutral
for public source-file SHA-256 entries in evidence receipts. Exact tracked-blob
rehashing confirms the flagged values describe public
`ExportCompanionAuthentication.swift` bytes; the PRs record this reviewed false
positive. No credential or scanner-policy change is involved.

The earlier CI42131938625 package host exited with signal 11/status139 without a
retained stack. It remains unclassified under #15; the last logged Mermaid case
is not a proved trigger. The owned-process diagnostic collector now retains fresh,
matching PID/helper reports on future failures. Later successful runs do not
explain that failure. The live audit has 17 open issues and 171 unchecked original
criteria. No whole issue is closed from component evidence alone. Owner-account
native execution remains held, and signing, release and final rights gates remain.

## External-file evidence update (2026-10-29; partial, #119/#115 open)

The six existing `ExternalFileChangesUITests` now **genuinely pass 6/6 in optimized Release arm64** on the #541 candidate (baseline `6a915a08`, plus cancellation callback teardown and isolated acceptance startup). Full package: **2812 tests / 384 suites passed**, two recorded known Neon issues. A cancellation-insensitive held-probe test reproduced and fixed retention of `contextCallback`. Serial 1/10 MiB snapshot/revision/probe component timings have raw samples and exact build hashes. See [the dated evidence and limits](downstream/evidence/issue-119-2026-10-29/README.md).

This supersedes the historical lack of a completed six-case run for this candidate only; historical E18 rows below describe their own dates. It does **not** close E18/#119/#115: one-active/one-latest-pending and shared four-worker admission, the remaining native behavior/fidelity matrix, MainActor I/O and complete performance/lifecycle evidence remain open. The optimized testable ad-hoc acceptance binary is not a shipping-signed release proof.

## Rules

- `implemented` means the intended code/product work exists; it does **not** mean release-proven.
- Automated package/unit evidence, real-app Release evidence and manual evidence are tracked separately.
- `build-for-testing` does not count as executed XCUITest evidence.
- Unknown/unavailable evidence is written `unverified`, never inferred as passed.
- P0/P1 block macOS 1.0. Development-time P2/P3 dispositions remain recorded historically, but #115 requires zero release-relevant P0/P1/P2 before the production RC; cosmetic P3 requires explicit owner acceptance.
- This ledger is refreshed from current `master` at the feature-complete gate and again on the exact E17 release candidate.

## Evidence columns

| Field | Meaning |
|---|---|
| Implementation | `done`, `open`, or a concise current state |
| Automated evidence | package/unit/integration/CI evidence relevant to the capability |
| Release-app evidence | evidence from the real app in Release configuration, including executed XCUITests where required |
| Manual evidence | recorded dogfood/recovery/accessibility/fidelity journey where required |
| Open P0/P1/P2 | unresolved release-relevant findings; link issue(s) rather than hiding them in prose |
| Release status | `unverified`, `blocked`, `accepted`, or `passed` with short reason |

## 2026-09-21 complete carry-forward audit

The final historical-debt search expanded beyond epic closure comments. It inspected:

- all closed epic issues E00-E15/E18-E21 and all closed non-epic issues;
- every available binding `planning/epic-XX-implementation.md`, including residual-risk/manual-evidence sections;
- all 77 merged pull-request descriptions through PR #114 for “deferred”, “residual”, “follow-up”, “unverified”, “known limitation”, and similar wording;
- `planning/issue-57-findings.md`, the extension design note, roadmap/hardening docs, and the full release ledger;
- current source at the known residual seams;
- production files changed since the Sep 19 source-marker audit. The Sep 19 gate had already grep-verified zero production `TODO/FIXME/HACK` markers; every production source file changed after that baseline was re-scanned. The only forward-looking source comments found map to tracked work: inert Markdown options (#53/E22) and the placeholder icon (E23).

The authoritative closure set is issue **#115**. Specific inherited-debt owners are:

- #53 — legacy MacDown preference migration + inert Markdown option cleanup;
- #79 — Mermaid/D2/Graphviz theme coherence;
- #88 — remaining real UI-test execution gaps;
- #116 — E19 math diagnostics/accessibility/delimiter/source-identity debt;
- #117 — E14 contribution/TOC/palette/export-targeting residuals;
- #118 — E12 export parity/resource security/budget/PDF evidence/responsiveness debt;
- #119 — E18 external-file manual/performance evidence;
- #120 — #57 Open/Save progress/race/latency carry-forwards;
- #121 — E11 HTML-preview request-root and resource-read races;
- E22 (#112) and E23 (#113) absorb the inherited editor/format/theme/Finder items named in their amended contracts.

Historical table rows below are retained as evidence of what was known at the time. They are **not** current release dispositions where #115 or one of the issues above supersedes them.

## E22 (#112) re-gate — 2026-10-02 (Slice 11)

**Editor language update, 27 December 2026.** The 17 missing labels below
belong to the October version. The [repeated extraction and compiled
language checks](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8114843997)
found all 17 on `2973749e`. Eleven retain their names and six use numeric
placeholders. All 692 comparisons passed across English, French, Japanese
and Polish. Keep language review and the wider layout checks open.

Baseline: `master` at `64fe71b` (PR #226). Last completed CI on `master` before it (`cbce54d`, run 37002283689, all green): Debug build, **Release build**, package build + tests — **2076 tests / 221 suites pass** — non-UI app-target tests — **291 tests / 46 suites pass** — `swiftformat --lint`, `swiftlint lint --strict`, compliance and project-inventory checks. XCUITests are **not** executed in CI (see "Known environment limits"); `build-for-testing` is not counted as UI evidence.

This section dispositions every E22 acceptance criterion. "Automated" means package/unit/integration tests in CI; "Release-app/manual" evidence is **unverified** unless stated, and stays so until #115 runs the exact release candidate. Nothing here is claimed as native-proven that was not natively run.

| E22 criterion | Implementation (slice → PRs) | Automated evidence | Release-app / manual | Status |
|---|---|---|---|---|
| Gutter/status bar across plain text and source formats without whole-document layout | Slice 2 (#124, #126, #127), #162; 10f metrics cache | `EditorLineIndex`/gutter/status suites; selection-only changes make zero document-metric scans (10f) | unverified | implemented |
| "Show invisible characters" no longer inert, TextKit 2 | Slice 2c (#127) | `EditorInvisiblesLayout` suites | unverified | implemented |
| Go to Line/Column correct for LF/CRLF/CR/Unicode | Slice 2b (#126); 10ae shared `SourceMap` CR/CRLF fix | `EditorLineIndex.utf16Offset` and Go-to-Line suites; SourceMap CR/CRLF/lone-CR tests | unverified | implemented |
| Multi-cursor typing/paste/delete/indent/occurrence/transforms, coherent undo | Slice 3 (#128–#138); 10e primary selection persistence; 10v IME fail-open | `EditorSelectionSet`/transaction/occurrence suites; 10af exhaustive mixed-ending Move Line permutation test | unverified | implemented |
| Markdown assists correct with multiple selections, never leak into non-Markdown | Slice 4a/4b (#140, #141) | profile registry + `FencedRegionClassifier` suites | unverified | implemented |
| Current-document find/replace (literal+regex, case, word, history, counts, select-all) | Slice 5 (#146, #149, #152); 10g/10w search domain; 10y regex cancellation (`.reportProgress`) | `EditorFindModel*` suites, `RegexCancellationTests` (pathological pattern is stopped, not just suppressed) | native deadline for pathological regex unproved (F08) | implemented; F08 native proof carried |
| Cmd-P Quick Open, no per-keystroke traversal | Slice 6 (#156, #157); 10t freshness, 10ab origin, 10ak/10al query/availability | index/Quick Open model suites; index freshness; stale-origin tests | unverified | implemented |
| Open Recent includes files as well as folders | Slice 6c (#161); 10n identity fix | `RecentFileDocuments` suites incl. path-reuse identity | unverified | implemented |
| Folder search: streaming, cancellable, filters, binary/symlink safety, explicit truncation | Slice 7a/7b (#167, #172); 10ao unavailable-index outcome | `WorkspaceSearchEngine*` suites | unverified | implemented |
| Replace in Folder previews and cannot silently overwrite a changed file | Slice 7c (#175); 10a metadata, 10h/10an cancellation, 10aj symlink-subtree authority | `WorkspaceReplace*` suites incl. external-writer, symlink and cancellation cases | anchored-fd (openat) authority not implemented — check-then-act window remains (shared with #118/#121) | implemented; residual recorded |
| Core text transforms format-neutral, one undo step, line-ending preserving | Slice 4c (#142–#144); 10b/10u/10af | transform suites; line-ending fidelity tests | unverified | implemented |
| `LanguageEditingProfile` comment/indent/pairing for source formats, no LSP | Slice 4a/4c; 9c `.tex` | profile + comment-toggle suites | unverified | implemented |
| Syntax override separates highlighting/edit mechanics from format/preview semantics | Slice 9d | override/persistence suites | unverified | implemented |
| Explicit reopen/save encoding, lossless checks; strict auto-detection | Slice 8a/8b; 10c, 10l, 10ai, 10am | `FileEncoding*`, `DocumentWriter` lineage, representation-failure naming | native encoding-menu proof stays with #88 | implemented |
| LF/CRLF/CR/Mixed visible, explicit undoable conversion, no implicit normalisation | Slice 8c; 10b, 10u, 10ae, 10af | `LineEnding*`, `TextRoundTripFidelityTests`, SourceMap/fence CR tests | unverified | implemented |
| Named scoped snippets (selection/clipboard/final caret, multi-cursor) | Slice 9e | snippet template/insertion/store suites | unverified | implemented |
| Existing preview/outline/math/diagrams/export/external-file/recovery remain green | all slices; 10a/10i/10m/10ag/10ah recovery & session hardening | full package + app-target suites green in CI (above) | #118/#119/#121 evidence debt stays with those issues | implemented |
| Large-file and 100k-path budgets measured | 10s Release measurement; 10x Release-enforced budgets | Release-built local measurement (1 MB Markdown: full highlight ≈0.25 s, full parse ≈0.20 s); 100k-path query budget Release-enforced | **#203: incremental reparse is O(n) (≈0.19 s for 1 MB), so the 50 ms keystroke budget is NOT met for ≥1 MB Markdown** | measured; **#203 open (P2)** |
| New UI localised; post-E22 E16 delta/pseudo-localisation green | — | `xcodebuild -exportLocalizations` on this baseline adds 17 keys that have no fr/pl/ja translation (search/replace/Go to Line status strings, e.g. "Folder Unavailable", "Searching…", "No Results"); many E22 literals (Quick Open, find bar, snippet and encoding/line-ending commands) are not in the catalog at all | none | **not done — E23 is not complete, so per Slice 11 this is recorded as a partial update; the final string freeze/translation is deferred to after E23/#115** |
| No E22-owned release-relevant P0/P1 remains | #183 audit F01–F23/R01/L01 dispositions in `epic-22-implementation.md` | see below | — | no known P0/P1; see residuals |

### #183 audit disposition at this baseline

Fixed with regression tests: F01–F05, F07 (shared source map), F09–F12, F14 (root-change, cancellation-during-protection and symlink-subtree mutation halves), F15–F23, R01, #174 metadata, plus the interaction-audit defects (Duplicate Line, IME fail-open, Move Line mixed-ending fusion, In-Selection retention). Delegated by design: F06/F13 and final export evidence → #118; R02 → #121; L01 → #17.

Residual, recorded rather than silent:

- **F14 anchored authority:** mutators refuse a symlink-resolved escape but are check-then-act; descriptor-anchored (`openat`) authority is shared low-level work with #118/#121.
- **F08 native deadline:** pathological-regex cancellation is proven by the engine-level test only; no native deadline proof.
- **F18/F19:** an active folder search is not auto-re-run when a rebuilt index lands (the next query picks it up), and results carry no explicit workspace-root-generation token (a root switch instead closes Quick Open and retires a running replace).
- **#173:** native activation/reveal lifecycle remains an open reproduction task.
- **#203 (P2):** O(n) incremental reparse vs the 50 ms budget at 1 MB.
- **Test infrastructure:** #155 (WebKit-dependent hangs), #159/#163/#215 (timing/fd-sensitive tests) are timing/environment-sensitive tests (#215 was reproduced on unchanged `master`); none is known to mask a product defect.

### Known environment limits (for the final report)

XCUITests do not run to completion in the available automation mode (timeout), so no UI-test evidence is claimed; a local iCloud-synced checkout produced spurious file-provider load (the active worktree is outside iCloud); a stale `DerivedData` can produce spurious link errors after package struct-layout changes (clean build resolves it); runner-network failures during package resolution are rerun, not treated as product failures.

## Initial roadmap scaffold

This initial table is deliberately conservative. It captures implementation status known from the roadmap while leaving release proof unverified until evidence is reconciled at the gate.

| Capability / epic | Implementation | Automated evidence | Release-app evidence | Manual evidence | Open P0/P1/P2 | Release status |
|---|---|---|---|---|---|---|
| E00 foundations | done | reconcile existing records | unverified | unverified | reconcile | unverified |
| E01 file/format core | done | reconcile existing records | unverified | unverified | reconcile | unverified |
| E02 workspace shell | done | reconcile existing records | unverified | unverified | reconcile | unverified |
| E03 native tabs/session restore | done | reconcile existing records | unverified | unverified | reconcile | unverified |
| E04 TextKit editor | done | reconcile existing perf/tests | unverified | unverified | reconcile | unverified |
| E05 highlighting/themes | done | reconcile existing perf/tests | unverified | unverified | reconcile | unverified |
| E06 Markdown engine | done | reconcile issue/PR evidence | unverified | unverified | reconcile | unverified |
| E07 native preview/scroll sync | done | reconcile issue/PR evidence | unverified | unverified | reconcile | unverified |
| E08 content outline | done | reconcile issue/PR evidence | unverified | unverified | reconcile live follow-ups | unverified |
| E09 folder browser | done | existing package/Release benchmark records exist; reconcile exact gate | unverified | unverified | reconcile | unverified |
| E10 editing assists | done | substantial package/UI smoke evidence exists | Release dogfood must be reconciled | manual Release matrix previously remained a confidence gate | reconcile | unverified |
| E11 multi-format/TeX source | `.tex` and `.latex` are deliberate source-only formats; neither routes to Markdown Preview. [E22 §9.6](epic-22-implementation.md) supersedes the E11 `appropriate highlighting` claim with a documented plain-text-styled fallback: the maintained `latex-lsp/tree-sitter-latex` grammar has no checked-in generated parser or published generated-source tag, while vendoring/generating one would add disproportionate unreviewed code. `highlightLanguageID` is therefore `nil`; the `%` line-comment editing profile remains available ([source commit `09a8ef90`](https://github.com/Joncallim/mostlytext/commit/09a8ef904466497716ff3497079a5b79ab85b8a9), [#6](https://github.com/Joncallim/mostlytext/issues/6)). | [Hosted CI 42551996856](https://github.com/Joncallim/mostlytext/actions/runs/42551996856) executes and passes both extension-open/no-preview cases, the CRLF-preserving TeX open/edit/save test, Save As to/from TeX, format recognition, `%` comment behavior and Syntax Mode selector forwarding; 3,724 package and 681 non-UI app tests pass. The relevant source/tests are unchanged from its tested head `68dd4089` through `d2253beb`. | Exact #8 candidate app journey unverified. | Exact #8 candidate manual journey unverified. | [#13](https://github.com/Joncallim/mostlytext/issues/13) HTML Preview residual and [#8](https://github.com/Joncallim/mostlytext/issues/8) final evidence gate remain open. | TeX source behavior qualified by hosted tests; exact-candidate release acceptance unverified. The #8 E11 row remains unchecked pending this ledger reconciliation. |
| E12 export/shared destination | done | **98** ExportService package tests pass (count corrected 2026-09-14; this row previously said 53, stale): cmark lifecycle, composer, resources/URL policy, file writer, derived-content fallback, fidelity corpus, offline/no-hosted-renderer, front-matter-title metadata (`ExportTitleTests`, 8 tests), derived-content failure isolation (`DerivedContentTests`: stale/overlapping/out-of-bounds contributions all preserve authored source) | Debug/Release build succeeds. **Self-contained HTML export independently verified 2026-09-14**: drove `ExportService.exportHTML` directly (the real pipeline, not a GUI export) to produce a real multi-construct document (headings, bold/italic/code, table, list, blockquote, an embedded image) as self-contained HTML, served it from a plain local HTTP server (zero MacDown 2 involvement) and opened it in an independent browser — renders correctly, and `read_network_requests` confirms exactly ONE request (the document itself: no separate CSS/JS/image fetch), proving genuine self-containment. No executed XCUITest of the Export… menu itself | **PDF pagination: a real, genuine automated test now exists but cannot execute in this environment** (2026-09-19, E15 pass). `PDFExportAdapterTests` drives the actual `PDFExportAdapter` — real `WKWebView` load, real `NSPrintOperation.run()`, real `PDFKit` validation, no mocks — against a 25-section, multi-code-block torture document and asserts real multi-page output with intact content. Confirmed via two full runs that it cannot complete here: one hung for ~3328 seconds before the suite failed, a second (after clearing stale daemons) failed fast and cleanly once `NSPrintOperation`'s child `WebContent` process was refused `launchservicesd`/`coreservicesd`/RunningBoard connections — the same "needs a real interactive GUI session" limitation already documented for `MacDown2UITests`, confirmed here to also affect `xcodebuild test`-driven `MacDown2Tests` runs whenever a real print pipeline is involved, not just full UI automation. The test is marked `.disabled` with this reasoning in its own doc comment rather than left enabled to risk hanging a future full test run (including CI) for the better part of an hour | none known at P0/P1; `epic-12-implementation.md` was never reconciled post-implementation — its documented symbol names (`CMarkHTMLBodyRenderer`, `DerivedCMarkInjector`) don't match the actual shipped files (`CMarkGFM.swift`, `InlineSentinelIndex.swift`, `DerivedContentComposer.swift`); functionally equivalent, but a documentation-only gap worth fixing before this epic is called fully closed out | **accepted with recorded residual evidence debt** — self-contained HTML is now real, independent evidence, not merely package-level; PDF pagination has a real, ready-to-run automated test (not just CSS-string-contains evidence) but genuinely cannot execute without a suitable interactive-GUI test environment — disclosed honestly, not assumed passing |
| E13 settings | Done — PR #52 (`bbfb010`) merged long before this ledger row was last touched; this row was simply never updated after implementation (a stale scaffold artifact, not a real signal). Reconciled 2026-09-14. Legacy-key migration map/import deliberately deferred to #53 during E13's own architecture pass — not an oversight | `AppSettings` package target: 5 source files, 5 test files, 28 tests, all passing as part of the full package suite (1186/1186); `UserDefaultsAppSettingsStoreTests.freshSuiteReturnsDocumentedDefaultsForEveryDomain` covers the documented-defaults/no-orphaned-keys criterion; storage is exactly 5 namespaced keys (general/editor/markdown/previewExport/formats), no scattered keys by design | Debug/Release build succeeds; no dedicated XCUITest for the Settings scene itself | live-apply-without-relaunch is architecturally sound (`@MainActor @Observable` single instance read via SwiftUI environment) but `epic-13-implementation.md` §18 itself records "no macOS dogfooding evidence exists" for this specific journey — an honest, already-disclosed gap, not newly found | none known at P0/P1; `epic-13-implementation.md` §2.2 describes a "Theme pane" that was never built (theme selection correctly stayed in its pre-existing menu command instead of being duplicated) — a documentation inaccuracy, not a functional gap; migration map (#53) is real, disclosed evidence debt | **accepted with recorded residual evidence debt** — the feature is implemented and automated-tested; live-apply dogfood and the migration map are open, tracked here and in #53 respectively, not silently assumed |
| E14 contribution seam/text filters | done — PR #56 (`36cc44c`) merged `master`, including all 5 post-#56 adversarial-review passes (`planning/epic-14-implementation.md` §20-25): `90d3472` and `36cc44c` are the same tree (verified via `git rev-parse ...^{tree}`), so that hardening was already in `master`, not separately unmerged work. Issue #57's Open/Save-latency/save-feedback/close-dialog fixes (`planning/issue-57-findings.md`) merged as PR #58 (`521191d`) | package `swift test --no-parallel`: 1140/1140 tests across 127 suites pass (contribution adapter, TOC, text-filter runner/process-lifecycle/adversarial corpus, palette model, save routing), re-run directly against merged `master`; app-target `MacDown2Tests` 115/115; swiftformat 0/427, swiftlint 0/427; hosted CI green on PR #58's own `pull_request` check | Debug + Release builds of app and `macdown2` CLI succeed, both locally against merged `master` and on hosted CI. XCUITest automation now executes in this environment (the earlier permission blocker resolved) — `MacDown2UITests/ExternalFileChangesUITests` ran for real and is covered under E18 below (not an E14 regression: unrelated code, see #59); E14 has no dedicated XCUITest coverage of its own (palette/text-filter UI is package+app-target-test covered, not XCUITest-covered) | issue #57's own new UI (palette responsiveness, save spinner, save-failure banner, close-dialog routing, two-window targeting) was live-verified against the real Release build with file content read back from disk as evidence (`issue-57-findings.md`); the broader E14 feature set (text-filter execution end-to-end via the real GUI, TOC contribution rendering) was not separately re-dogfooded this session beyond its existing automated coverage | none known at P0/P1 for E14 itself; #59 (E18, external-file-change UI not updating) was found during this work but is unrelated code, tracked separately | **passed** — PR #58 merged (`521191d`) with real evidence above; the original manual-verification gate this row was blocked on is satisfied for issue #57's own changes |
| E18 external-file reconciliation | implementation/issue reopened ([#59](https://github.com/Joncallim/macdown_2/issues/59)) pending full-suite re-verification | package tests pass with synthetic `FileBackingIssue`/observation injection (`DocumentFileMonitorMissingFileTests.swift`, `ExternalFileControllerRecoveryTests.swift`); new real-watcher coverage added (`DocumentFileMonitorLiveWatcherTests.swift`, PR #68) using the actual kqueue-backed `LiveDocumentDirectoryWatcher`, not fakes | **Root cause found and fixed** (PR #71, `a11d7c3`, 2026-09-14): `ExternalFileController.bind(fileURL:document:generation:)` called a redundant `monitor.cancel()` immediately before `monitor.bind(to:...)`, double-incrementing `DocumentFileMonitor.generation` per bind cycle so it was permanently one step ahead of `ExternalFileController.lifecycleGeneration` — the `handle(_ context:)` guard failed for every observation, forever, not a race. Verified fixed via live GUI reproduction (Debug + Release, both plain atomic rename and `FileManager.replaceItemAt`) and a real XCUITest run's own failure-diagnostic accessibility snapshot showing the editor's `TextView` correctly holding new disk content. **A fresh, this-session re-execution of the full six-scenario `ExternalFileChangesUITests` suite against the merged fix could not be obtained**: three attempts hit three distinct local-tooling failures in turn (a code-coverage-instrumentation linker break in the unrelated `TreeSitterYAML` SPM target, a stale `testmanagerd` daemon, and a recurrence of this session's previously-documented "Timed out while enabling automation mode" OS-level gate) — none are code regressions, but none let the suite actually run to completion this session | independently reproduced by the owner in real-world use outside this session, then confirmed via automated XCUITest pre-merge (see PR #71/#59) | **P1 core defect fixed** ([#59](https://github.com/Joncallim/macdown_2/issues/59), reopened) — remaining gaps are (a) [#70](https://github.com/Joncallim/macdown_2/issues/70), P2, the "Reloaded from disk" transient banner not reliably becoming accessible within the test's polling window (no data-safety impact — the document content itself updates correctly), and (b) fresh full-suite execution evidence blocked by local UI-test tooling instability, not by the fix | **accepted with recorded residual evidence debt** — the core data-safety defect (content never updating) is fixed and evidenced through real, non-mocked reproduction; the ledger does not claim the six-test suite currently passes, since that has not been freshly re-observed this session, and #59 stays open until it is (or until an explicit owner acceptance is recorded here) |
| E19 math | Done. Core feature (Slices 1-4) merged as PR #61 (`306e291`) with a completed pre-merge adversarial review. Three further P1 defects found post-merge by the automated review bot were reproduced and fixed on PR #62 (`epic-19-codex-fixes`), **merged into `master` at `e12ee9b`** (2026-09-13) — this is the current `master` HEAD, reconciled directly against it on 2026-09-14, not inferred from an unmerged branch | Re-run directly against `master@e12ee9b` on 2026-09-14, not carried forward from the PR: package `swift test --no-parallel`: **1183/1183 across 130 suites** at first re-verification, **1186/1186** after this session's own nested-code-fence fix below (3 new tests, all passing); app-target `MacDown2Tests` **138/138 serially** (parallel run shows the same 2 of the 3 previously-documented `WindowCoordinatorSaveAs*`/`ExternalFileController*` tests flaking — reproduced independently, confirmed pre-existing/unrelated to E19, not a regression); Release build of the app succeeds cleanly (`xcodebuild ... -configuration Release build`) | Two real dogfood passes were completed **before** PR #61 merged (inline/display rendering, malformed-equation marker, partially-typed-equation safety, escaped-`$` literalness, the `$5, $10` grammar ambiguity, dark/light legibility, code-fence protection) — see PR #61 evidence. **The post-#62 fix pass has still never been visually re-verified in the real app.** The prior session recorded this as blocked by an exhausted screen-capture/accessibility tooling failure; this session independently attempted the same check via a different mechanism (an OS-level app-control permission grant) and the grant was declined, so the check remains outstanding for an independent, unrelated reason. This is not evidence the fixes are wrong — §20's pipeline-level tests exercise the real `ParseEngine`/`ExportService`/cmark path that produces the actual export HTML — but it is not a substitute for seeing Preview render the three fixed cases on screen, and the ledger records it honestly as still open rather than assuming the prior session's blocked attempt would have passed | pre-merge: two real defects found and fixed by the pre-merge adversarial review (a code-fence content-corruption gap; a PDF dark-theme contrast bug), one Preview/Export divergence found and fixed by dogfood (multi-line display math). Post-merge: three further real defects found by the automated review bot and fixed — (1) an escaped `\$` immediately before real math absorbed the real equation's opening delimiter, losing it entirely; (2) inline code containing math-like text was treated as math, and cmark's sentinel-substitution mechanism does not run inside a CODE node, so the exported document showed a literal garbage sentinel string instead of the author's code; (3) exported equations rendered roughly 3× too large because the `<img>` tag carried no `width`/`height` DPI hint for its 3×-scaled PNG | none known at P0/P1; **the fourth previously-documented residual risk — "a code fence nested inside a list item or block quote (not top-level) is not covered by the code-fence exclusion fix" — was investigated on 2026-09-14 rather than left as an assumption, and found to be real on both the Export and Preview sides.** Export (`MathContribution.excludedRanges(in:)`) is **fixed** — it scanned only `document.blocks` (top-level), now recurses into `block.children` (see `epic-19-implementation.md` §21). Preview (`MathPreviewPreprocessor`) had the same underlying gap — **fixed 2026-09-19 (E15 pass, issue #63, closed)** with a real, dedicated `FencedCodeBlockScanner` (`Math` target, 12 own tests: top-level/indented/blockquote-nested fences, tilde fences, blank lines inside the fence body, mismatched/short closing runs, unterminated fences, a backtick-in-info-string non-fence) rather than relying on `InlineCodeSpanScanner`'s coincidental protection, which broke on exactly the case #63 reported (an internal blank line inside a nested fence). `MathPreviewPreprocessorTests`' two dedicated regression tests for this now assert NO corruption (previously documented the bug); three other residual risks remained at E19 closure and are now mandatory pre-1.0 work in #116: (1) structured malformed-math diagnostics; (2) an accessible Preview representation for rendered equations despite Textual's current API limit; (3) the inherited escaped-dollar Preview tokenizer bug | **accepted with recorded residual evidence debt** — automated evidence is fully re-verified on the exact merged `master` SHA (`e12ee9b`) plus this session's own nested-code-fence fix (1186/1186), not carried-forward or assumed. (a) **Large-equation-document performance measurement: closed 2026-09-19 (E15 pass)** — `MathRenderingPerformanceTests` (real, non-mocked `MathImageRenderer`/`SwiftUIMath` calls) renders a representative 100-equation mix of inline/display LaTeX (fractions, roots, sums, integrals, matrices, limits) in **145 ms** against a 10-second budget, and a single complex display equation in under 1 ms against a 500 ms budget — math rendering is not a performance concern at any realistic document size. One gap remains: (b) the live visual re-check of the three post-#62 fixes, blocked by a declined app-control permission rather than the prior tooling failure. Not P0/P1 — the underlying fixes have real, non-mocked pipeline-level test coverage — so this row is not a release blocker, but it is not `passed` either |
| E20 Mermaid diagram platform | Done. Slices 1-5 merged (issue #45; PRs #74-#78) per `planning/epic-20-implementation.md`. A real, offscreen, sandboxed `WKWebView` pool renders a bundled, pinned copy of Mermaid (11.17.2, MIT, LICENSE vendored) into two representations from one render call: genuine vector `svg` for Export (spliced through E12/E14's existing, unmodified `ExportDerivedContribution` path — zero composer changes needed), and a real WebKit-rendered raster `pngData` snapshot for native on-screen Preview display. The `pngData` split is itself a real finding, not an assumption: a Slice 4 spike against actual Mermaid output proved AppKit's own SVG decoder cannot display it (`<foreignObject>` labels silently dropped entirely; the `htmlLabels:false` escape hatch then mispositions native `<text>` on every node) — recorded as an as-built note rather than discovered later and hidden | Real, non-mocked evidence throughout — no fakes stand in for WebKit or Mermaid anywhere in the suite. Package: `DiagramsTests` 19 tests (pure-Swift model/scanner/cache/contribution, fake renderer only here), `DiagramRenderingTests` 11 tests (real `WKWebView` + real bundled Mermaid: real render, malformed-syntax handling, pool recovery after a failure, timeout enforcement, output-size rejection, bounded concurrent pool usage, lazy reinitialization after shutdown, `securityLevel:'strict'` verified to actually suppress a `click "javascript:..."` directive in real output, and a 12-node/subgraph diagram exercising real layout complexity). App target: `MermaidExportRegistryTests` (4, real end-to-end Export composition into self-contained HTML with genuine inline `<svg>`, no external references), `MermaidPreviewIntegrationTests` (3, real parse → real `PreviewBlock` slicing → real fence-delimiter stripping → the actual shared renderer instance the app wires into both Export and Preview → a magic-byte-validated real PNG). Full package suite 1225/1225; app-target `MacDown2Tests` suite 147/147; `swiftformat`/`swiftlint --strict` clean (run exactly as CI invokes them); Debug and Release app builds both succeed | **`MermaidPreviewUITests` (2 tests) now executed for real (2026-09-18, during EPIC-21 Slice 6 reconciliation)** — this session's environment, for the first time, allowed genuine XCUITest execution past the "Timed out while enabling automation mode" gate that blocked every prior attempt (documented below as historical context). Both tests passed: a real diagram renders to `mermaidDiagramImage` in the live app; a malformed fence surfaces `mermaidDiagramError`. *Prior history, kept for the record*: execution was attempted twice in an earlier session and blocked both times by that same OS-level Accessibility/Automation negotiation failure; a live visual dogfood pass (screenshot) was also attempted and blocked by screen/display-capture access at that time. Neither block reflects this session's actual result | none known at P0/P1. Theme colors are threaded through `MermaidRenderContext` for real but not yet acted on by the renderer (every diagram renders with Mermaid's own default theme regardless of the app's active theme) — a disclosed, deliberate Slice 2 scope limit, not an oversight; the render timeout (5s) and output-size ceiling (2MB) defaults are provisional pending calibration against real large diagrams. Reconciling E20's acceptance criteria against the shipped code also found no interactive copy-as-SVG affordance exists despite being a literal AC item — filed as #86, not fixed here | **accepted, UI-test evidence gap now resolved** — the rendering pipeline (real sandboxed JS execution, a genuine display-mechanism pivot found and fixed via direct evidence, Export/Preview sharing one cache) has thorough, real, non-mocked automated proof at package, app-integration, and now genuine UI-test level; the copy-as-SVG gap (#86) is real, disclosed, and tracked separately, not a release blocker on its own |
| E21 candidate engineering renderers | Done. Architecture accepted D2 (MPL-2.0) and Graphviz (via `@viz-js/viz`, MIT wrapper / EPL-2.0 core, both LICENSEs vendored with a disclosed nuance note) as real renderers on the same shared `DiagramWebKitPool` infrastructure generalized out of E20's own pool (not a retrofit of Mermaid's renderer itself); WaveDrom was historically DEFERRED at E21 closure over the real `eval()`/CVE-2026-50733 finding; the 2026-09-21 closed-epic audit (#115) finalises the macOS 1.0 disposition as **REJECTED FOR 1.0** (recorded on #46). No WaveDrom runtime ships. All 6 slices merged (PRs #81-#85 plus this reconciliation) per `planning/epic-21-implementation.md` | Real, non-mocked evidence throughout, mirroring E20's bar exactly. Package: `DiagramsD2Tests`/`DiagramsGraphvizTests` (pure-Swift model/scanner/cache/contribution), `D2RenderingTests`/`GraphvizRenderingTests` (9 tests each, real `WKWebView` + real bundled D2 0.1.33 / viz-js 3.30.0: render, malformed-syntax handling, pool recovery, timeout enforcement, bounded concurrent pool usage, a moderately complex real diagram, whitespace-only-source safe-completion). App target: `D2ExportRegistryTests`/`GraphvizExportRegistryTests` (real end-to-end Export composition), `D2PreviewIntegrationTests`/`GraphvizPreviewIntegrationTests` (real parse → slice → strip → shared renderer → real `<svg>` output), `MixedDiagramRendererIntegrationTests` (Mermaid+D2+Graphviz rendered concurrently against the same shared instances the app wires, confirming independent failure isolation and ~1.9s wall-clock for three real WebKit renders in parallel, not serialized). Full package suite 1270/1270; app-target `MacDown2Tests` suite 160/160 (serial); `swiftformat`/`swiftlint --strict` clean; Debug and Release builds of app and `macdown2` CLI all succeed. Unlike Mermaid, neither D2DiagramBlockView nor GraphvizDiagramBlockView needs a raster fallback — a real Slice 0 spike proved both languages' plain-element SVG output (no `<foreignObject>`) displays correctly via AppKit's own `NSImage` decoder, so `svg` alone serves both Export and native Preview display | **`D2GraphvizPreviewUITests` (4 tests) executed for real** — genuinely run to completion in this session's environment, not just built: a valid `d2` fence renders to `d2DiagramImage`, a malformed one surfaces `d2DiagramError`, and the same pair for `dot`/`graphviz`. All 4 passed. As a direct side effect of this environment cooperating for the first time this session, `MermaidPreviewUITests` (E20's own previously-`unverified`-and-blocked suite) was also re-attempted and **both tests now pass for real** too — that specific E20 evidence gap is resolved as of this reconciliation. Running the full `MacDown2UITests` target in the same session surfaced a separate, real, pre-existing finding — 15 of the other 30 tests (across `EditingAssistsUITests`/`EditorTypingUITests`/`ExternalFileChangesUITests`/`FolderBrowserUITests`/`MultiFormatUITests`/`OutlineNavigationUITests`) fail when actually executed, confirmed via an isolated `git worktree` at the pre-EPIC-21 commit to be pre-existing and NOT caused by this epic's work — filed as #88 rather than silently noted only here | none known at P0/P1. Theme colors are threaded through `D2RenderContext`/`GraphvizRenderContext` for real but not yet acted on by either renderer — the same disclosed, deliberate scope limit already recorded for Mermaid (issue #79); D2's harness CSP grants `'unsafe-eval'` (broader than Graphviz's) because D2's own compiled WASM-to-JS bridge genuinely uses string-to-JS `eval()` internally — disclosed and bounded by the sandbox's other containment (no network, no file access beyond the resource dir), not an oversight. Reconciling this epic's acceptance criteria against the shipped code also found that neither D2/Graphviz nor Mermaid has an interactive copy-as-SVG affordance despite it being a literal AC item for both epics — filed as #86, not fixed here | **accepted with recorded evidence debt** — the rendering pipeline for two more real, sandboxed diagram engines is thorough, real, non-mocked, and now includes genuine executed UI-test evidence for all three diagram languages (a first for this project — every prior UI-test row for diagrams was blocked by environment); the copy-as-SVG gap (#86) and the newly-surfaced broader UI-test fragility (#88) are real, disclosed, and tracked, not release blockers on their own |
| Text round-trip fidelity corpus | gate work | — | unverified | unverified | — | unverified |
| Critical XCUITest execution | gate work | build-only evidence is insufficient | unverified | local-Mac run acceptable if hosted unavailable | — | unverified |
| Public identity freeze/migration map | gate work | — | — | owner decision required | — | unverified |
| E15 whole-app polish/first-run | in progress (started 2026-09-19). Done: #86 (copy-as-SVG) resolved; #70 (reload banner) resolved as a side effect of the #88 fix; #63 (nested-fence math corruption) fixed; E12 PDF-pagination and E19 math-rendering-performance evidence debt closed; icon-only-button VoiceOver labels added; UI-test reliability substantially advanced; **text round-trip fidelity corpus executed** (`TextRoundTripFidelityTests`, 12 real `FileStore.write`/`readSnapshot` round trips against real temp files: CRLF/mixed/bare-CR line endings never normalized, final-newline state in all three shapes, emoji including ZWJ/skin-tone/flag sequences, CJK, combining diacritics + RTL Arabic, a 2.9MB/50000-line large document, a no-op re-save producing byte-identical output, and Save As preserving content+encoding+BOM — no unexpected normalization found anywhere; complements `FileEncodingTests`' existing encoding/BOM/external-rewrite coverage). **App icon gap closed 2026-09-20** — PR #99 added a functional placeholder `AppIcon.appiconset` (all 10 required mac sizes, code-generated via `MacDown2/scripts/generate_placeholder_app_icon.swift`) wired into `project.yml`; the app previously had no icon at all (`CFBundleIconName` referenced nothing, no `Assets.car`/`.icns` existed in the built bundle). This is explicitly a functional stand-in, not final design work — real icon artwork/marketing assets remain open, deliberately deferred to the release owner's judgement, not an oversight. **Whole-app 20-tab performance measurement closed 2026-09-20** — PR #101 added `WholeAppTabScalePerformanceTests`, exercising `WindowController`'s real per-tab-identity caches (`EditorTextSystemStore`, `SyntaxHighlightStore`) at a realistic 20-tab scale (varied 20-200 KB documents) rather than a synthetic benchmark. Measured: materializing 20 tabs takes ~267 ms (5000 ms budget); re-visiting all 20 already-open tabs — what a real tab switch does — takes ~0.02 ms (50 ms budget), confirming the cache design's cheap-switch property is real, not assumed. A genuine defect was found and fixed while landing this: the test's first version never released the 20 real `EditorTextSystem`/`NeonSyntaxHighlighter` graphs it built, which — since Swift Testing runs every suite in one process — starved `WindowCoordinatorPaletteOriginTargetingTests` of the same real AppKit resources and made it fail on two separate hosted CI runs; root-caused by reproducing it, confirming it absent on `master` via `git stash`, then fixing it with the same `evictAll()` calls `WindowController.windowWillClose` makes for a real closed tab. **First-run welcome screen closed 2026-09-20** — PR #103 added a first-launch-only welcome window (`FirstRunView`/`FirstRunWindowController`/`WindowCoordinator+FirstRun.swift`) with two real actions: "Start Writing" (the existing new-document flow) and "Open a Sample Document" (a new tab seeded, through the same `TabStore.updateActiveDocument`/`FileDocument.updatingText` API a live edit uses, with a short Markdown tour covering formatting, code, math, and a Mermaid diagram). Gated by a single `UserDefaults` bool read in `AppDelegate` rather than a new `AppSettings` JSON-domain field, deliberately avoiding that domain's Codable-migration risk for an added key. A real XCUITest (`FirstRunUITests`) exercises both actions; local execution is blocked by this environment's already-documented "Timed out while enabling automation mode" limitation, kept rather than deleted per this repo's practice, and CI's own hosted `build-and-test` job (which excludes `MacDown2UITests` for the same pre-existing headless-runner reason as every other UI test) passed cleanly with it present. **⚠️ FINAL RELEASE ASSET REQUIRED — app icon.** Per explicit owner direction (2026-09-20): the placeholder icon (PR #99) is accepted as an interim development asset ONLY, is NOT the final MacDown 2 1.0 icon, and is an external release-asset dependency — the owner will produce/provide final artwork separately using tooling outside this environment. This is NOT classified as a P0/P1 software defect and does NOT block E16/E17 engineering work. Verified this pass: the asset catalog and build pipeline are correctly configured for a drop-in final icon (all 10 required `mac`-idiom size/scale slots present in `AppIcon.appiconset/Contents.json`: 16/32/128/256/512pt × 1x/2x); a fresh Release build (`clean build`) genuinely consumes the catalog — `actool` compiles with zero warnings, the built `MacDown2.app/Contents/Resources/` contains a real `Assets.car` (166 KB) and `AppIcon.icns`, and `Info.plist` carries both `CFBundleIconFile` and `CFBundleIconName` as `"AppIcon"`. A designer/owner can replace the 10 PNGs in place with zero build-pipeline changes required. **This must be replaced before production 1.0 release is authorised.** **Liquid Glass/visual coherence code audit completed 2026-09-20** — checked the whole app target for the acceptance criteria's specific failure modes rather than a vague pass: zero custom `.background()` calls behind any `.toolbar`/titlebar (`WorkspaceShellView`'s toolbar uses plain `.toolbar { }` with no background override — native chrome, automatic Liquid Glass); exactly 3 `Material` usages in the entire app target, each a single, non-stacked overlay (`CommandPalettePanel`'s floating panel background, `ContentAreaView`'s bottom status strip, `HTMLPreviewPane`'s mode-picker chip) — zero glass-on-glass stacking; sidebar uses `NavigationSplitView` + `.listStyle(.sidebar)` (fully native, automatic material/scroll-edge behavior, no custom override). Combined with PR #105's dark-mode/bold-text/large-text render evidence for the populated editor (which includes this same status-strip material), this closes the toolbar/sidebar/material acceptance criteria at the code level; live visual confirmation on a real display remains part of the carried-forward manual RC pass below, same as VoiceOver. | package/app-target suites green throughout (see individual PRs); full package suite 1296/1296; app icon PR #99: `actool` compiles the catalog with zero warnings, `Assets.car`+`AppIcon.icns` now genuinely present in Debug and Release builds (verified via `ls`), CLI target build unaffected | icon-generation script and PNG outputs visually verified via direct image inspection (512×512 and 32×32), not the live app UI. **Deterministic render evidence added 2026-09-20 (PR #105)**, replacing whole-screen capture: 15 representative states (empty/populated editor, preview-only, dark mode, bold text, accessibility-large-text, first-run welcome, settings, 2 external-file notices, math inline+display, Mermaid/D2/Graphviz) rendered from real production views via SwiftUI's `ImageRenderer` — the same engine `MathImageRenderer.swift` uses in shipping code — asserting each produced a correctly-sized, non-blank image (no snapshot-diffing dependency added; judged not worth the maintenance burden for a first pass). `colorSchemeContrast`/`accessibilityReduceMotion` were tried and confirmed **read-only** in this SDK (compiler-rejected, not assumed), so `legibilityWeight`/`dynamicTypeSize` were substituted as genuinely-controllable accessibility conditions instead. CI executed and passed the full suite on a fresh runner. Independently, a standalone SwiftPM executable exercising the same math/Mermaid/D2/Graphviz renderer APIs was built and run this session, and all five outputs were **personally, visually inspected** (not assumed): both math cases typeset correctly, and all three diagram engines rendered their real "Write → Preview → Export" test diagram correctly. | 2026-09-20, second live-dogfood attempt via `computer-use` (per explicit owner direction to try once more): real progress over prior fully-blocked attempts (the app became grantable/enumerable, real window geometry returned) but screen-capture failed outright (`audio/video capture failure`); System Settings/VoiceOver Utility access was declined. Per subsequent owner direction, this specific route is now closed — no further attempts at whole-screen capture will be made. **Accessibility evidence obtained via non-VoiceOver mechanisms instead**, per owner disposition: (a) a real `AXUIElement`-based accessibility-tree walker was built and run against the live app process (this session's shell already holds real, working Accessibility permission — confirmed via `AXIsProcessTrusted() == true`, a mechanism independent of both screen capture and XCUITest automation mode) — it successfully walked and printed the app's entire real menu-bar accessibility tree (2373 elements: every menu, item, title, identifier, enabled state — zero missing-name findings), but per-window *content* (editor/sidebar/preview) is not exposed: `kAXWindowsAttribute`/`kAXFocusedWindowAttribute`/`kAXMainWindowAttribute` all resolve to a degenerate self-referential proxy, and `NSRunningApplication.activate()` returns `false` — independent, empirical confirmation (a third distinct code path, after screen capture and XCUITest automation-mode negotiation) that this environment has no real interactive WindowServer session, not a new or different blocker to chase further; (b) a source-level static audit checked every `Image(systemName:)` and icon-only `Button` in the app target for a missing accessible name — 9 candidates were flagged by an automated grep pass, and every one was manually reviewed: the `Image` instances are decorative icons paired with adjacent descriptive `Text` (SwiftUI's own default already excludes plain `Image` from the accessibility tree unless a label is explicitly added, so these are correct as-is, not a defect), and the icon-only `Button`s already carry a `.accessibilityLabel`/`.help` just beyond the audit script's context window (verified by reading the actual surrounding code) — **zero genuine new accessibility defects found** this pass; no production UI was changed to satisfy the audit tooling. **Distinguishing what this leaves outstanding, per owner's explicit framework**: automated accessibility evidence obtained (menu-bar AX tree, static label audit) ✓; visual/render evidence obtained (PR #105, personally inspected) ✓; genuine product accessibility defects fixed this pass: none found/needed ✓; **OS/environment-blocked manual checks still outstanding**: (i) live VoiceOver interaction over the document window/sidebar/outline/derived-content — requires a suitably-permissioned Mac with a real interactive session, classified as a **manual RC verification requirement**, not silently passed; (ii) `MacDown2UITests`' real accessibility-tree-query execution (`FirstRunUITests` and every other UI test in the target) — blocked locally by the same no-WindowServer-session root cause (XCUITest's "Timed out while enabling automation mode"), and deliberately excluded on hosted CI (documented, pre-existing, headless-runner limitation in `ci.yml`) — also a manual RC verification requirement. | none known at P0/P1 at E15 closure; **#53 and #79 are now promoted by #115 to required pre-1.0 closure**, alongside the manual/icon evidence previously carried from E15 | **E15 closure reconciliation completed 2026-09-20**: master's post-merge CI (fresh runner, `swift build`+`swift test --no-parallel` for the full package suite plus the full non-UI `MacDown2Tests` app-target suite) passed cleanly (run 35505680914); `swiftformat --lint`/`swiftlint --strict` (CI-exact invocations) both 0 violations; Debug, Release, and `macdown2` CLI builds all succeed; `gh issue list --state open` shows zero P0/P1-labeled issues (6 open: the E15/E16/E17 tracking epics themselves, plus #88/#79/#53, all already disclosed/accepted above). **Accepted — release prerequisites recorded, not release-blocking for E16/E17**: two explicit, carried-forward pre-1.0-release requirements remain (final production app icon; a final human/live VoiceOver + visual sanity pass on a suitably-permissioned Mac), both are external/manual, not software defects, and do not block continued engineering work |
| E16 localisation/string freeze | in progress (started 2026-09-20, unblocked by E15's acceptance). **String Catalog infrastructure + first hardcoded-string sweep, PR #108** — `Localizable.xcstrings` added to the app target; `xcodebuild -exportLocalizations` audit flagged 32 real "non-literal key" findings, fixed down to 11 (real evidence, re-run to confirm the count actually dropped, not just claimed). **Second sweep — app-target extraction blind spot + 8-package resource-bundle gap, PR #110** — the remaining 11 were investigated individually rather than mechanically wrapped: real Xcode blind spots (`Text`/`transientStatus`-style custom parameters typed `String`/`LocalizedStringKey` that the extractor cannot trace through even when correctly typed) fixed by retyping to `Text` at the call site, verified by confirming the previously-missing literal VALUES now actually appear in the catalog's JSON, not just that the warning went away. Separately, an `Explore` agent's grep-based audit (not the extraction tool) found a much larger structural gap: 8 of 9 `MacDownKit` package targets had **no resource bundle at all** — `String(localized:)` calls inside them compiled fine but could never connect to any translation catalog, silently falling back to the English literal on every locale. Fixed by adding `resources: [.process("Resources")]` + a catalog skeleton to all 8 targets and wrapping ~70 diagnostic-message call sites across them. **Third sweep — a second, previously-undiscovered app-target gap, plus real translations (this pass)**: while scoping 16C, found that `PreviewContributionAdmission.swift`, `PreviewContributionAdapter.swift`, and `PreviewContributionSession.swift` (Preview's math/diagram contribution-admission pipeline) contain 15 more `String(localized:)` literals that never reached the catalog at all — a distinct gap from the 32→11 sweep above, not a residual of it. Also found and fixed a genuine functional bug while investigating: the one pluralized string (`^[count valid placement](inflect: true)...`) was resolved with `String(localized:)`, which does **not** interpret Foundation's Automatic Grammar Agreement markup — only `AttributedString(localized:)`/`Text` do — so the raw, unresolved `^[3 valid placement](inflect: true)...` markup was leaking into the Preview diagnostics panel in English, independent of any locale. Verified empirically with a standalone `swift` script before fixing (confirmed `String(localized:)` returns the markup literally; `AttributedString` correctly resolves "3 valid placements"/"1 valid placement"); fixed by resolving through `AttributedString` and storing the resolved plain string. **16C — real (not pseudo) translations added for `fr`/`pl`/`ja`** across all 10 catalogs (app target + 9 packages, 141 keys), chosen to cover three materially different CLDR plural-rule families (French one=0∨1, Polish one/few/many/other, Japanese other-only) per the epic's "pluralised strings correct in ≥3 materially different plural-rule languages" criterion. `String.LocalizationValue`'s actual key-format rules were verified empirically (not assumed) with a throwaway `swift` script: `String`→`%@`, `Int`→`%lld`, `Int32`→`%d`, `Double`→`%lf` — this differs from `Text()`'s `LocalizedStringKey`, independently observed to use `%@` uniformly. The one plural entry's `.xcstrings` "substitutions"/"variations" structure was hand-authored and verified to compile to a correct `.stringsdict` (`NSStringPluralRuleType`, `one`/`few`/`many`/`other` as appropriate) via `xcrun xcstringstool compile` — Apple ships no other way to validate a hand-edited plural catalog entry outside Xcode's own (non-scriptable) String Catalog editor. All 10 catalogs individually verified to compile cleanly for `en`/`fr`/`pl`/`ja` this way. A real `.tx/config` (Transifex CLI, `XCSTRINGS` file type — confirmed via Transifex's own documentation, not assumed) and a documented push/pull workflow were added (`planning/epic-16-implementation.md`); the org/project slugs are honest placeholders since creating an actual Transifex organization needs the release owner's account — a genuine external dependency, exactly like the final app icon, and does not block anything else in this row. Native-speaker review of the seeded `fr`/`pl`/`ja` text is recorded as a pre-1.0 release prerequisite (parallel to E15's icon/VoiceOver prerequisites), not silently assumed production-quality. **16D — pseudo-localization/layout evidence added**: `PseudoLocalizationLayoutTests.swift` renders the populated editor, first-run, settings, and external-file-conflict views under `fr`/`pl`/`ja` via `.environment(\.locale:)` (real production views, `ImageRenderer`, same style as E15's `RenderedStateEvidenceTests`), plus two synthetic-long-label structural tests (a `ShortcutHint`-style fixed-width row and a narrow list row) using a deliberately worse-than-any-real-translation pseudo-localized string, and a locale-parameterized resolution test for the one pluralized string across `en`/`fr`/`pl`/`ja` asserting no unresolved-markup leakage and that singular/plural forms actually differ. **16E — terminology consistency**: reviewed the complete English string surface (all ~200 strings across the app target and 9 packages, read in full this pass) against the epic's terminology list (Preview/Export/Outline/Sidebar/Diagram/Mermaid/D2/Graphviz/Settings/Open/Save/external-file-change/filter language) — already consistent throughout; no copy changes made (no churn for its own sake, per the epic's explicit instruction). **16F status**: PR #111 (this pass's work) passed hosted CI in full on the second attempt — the first CI run caught two real issues this local pass could not verify (a `swiftformat` violation introduced by a post-verification edit, and a genuine test-design bug in `shortcutHintHandlesVeryLongLabel`: `ImageRenderer`'s transparent-canvas output made premultiplied-alpha black text and a transparent background share identical RGB channels, so the RGB-only blank-detector saw no difference even though text was drawn — fixed with an explicit opaque background). Every other new test passed on the first CI run, including all four locale-parameterized production-view renders (fr/pl/ja) and the plural-resolution test across en/fr/pl/ja — real, CI-confirmed evidence that the seeded translations and the inflection-bug fix work end-to-end. **PR #111 merged 2026-09-21 (commit `eca77d3`).** Per the 2026-09-21 controlled reopening (see status header above), this is accepted as the current interim localisation baseline, not the 1.0 string freeze — the final freeze is deferred until E22/E23 land and #115 closes. | this pass: package `swift build` clean; full package suite **1296/1296 passed** (405.8s, `--no-parallel`); app target Debug build succeeds (clean, from a `xcodegen generate` regen); `swiftformat --lint`/`swiftlint --strict` (CI-exact invocations, whole `MacDown2/` tree) **0 violations across 531 files**; all 10 `.xcstrings` catalogs individually compile cleanly for en/fr/pl/ja via `xcrun xcstringstool compile`. The app-target `MacDown2Tests` suite (including the new `PseudoLocalizationLayoutTests`) could not run locally on this host — `xcodebuild test`/`test-without-building` hung indefinitely at "Resolve Package Graph" across three separate attempts (0% real progress after 20+ minutes each, confirmed via `ps`), a local-only daemon limitation already documented earlier this session. **Hosted CI ran it instead and is the authoritative result**: run 35540651787 (first push) correctly caught the two real issues above; run 35543275680 (after both fixes) passed in full — `build-and-test` and `lint` both green — confirming the app-target suite, including every new test, genuinely passes, not merely that it was expected to. | `xcodebuild -exportLocalizations` output personally inspected across all three sweeps (32 → 11 → 0 app-target findings, each reviewed individually, not just counted); the SPM-package resource-bundle gap found by grep-based audit rather than assumed absent; the `AttributedString` vs `String(localized:)` inflection behavior difference verified empirically with a standalone `swift` script before it was relied on for a fix; the hand-authored plural `.xcstrings` structure verified structurally via `xcrun xcstringstool compile` producing a correct `.stringsdict`, not assumed correct by inspection alone. | genuinely external/deferred: a real Transifex organization/project (needs the release owner's account — the `.tx/config` resource layout and workflow are real and usable today, only the org/project identity is a placeholder); native-speaker QA of the seeded fr/pl/ja text (recorded as a pre-1.0 release prerequisite); the remaining priority locales (zh-Hans, zh-Hant, de, es, ko-KR) beyond the three seeded here — honestly scoped as future community/Transifex contribution since the epic's acceptance criteria only requires "at least one" shipped locale plus three plural-rule families, both now met. | none known at P0/P1 (the inflection-markup-leak bug found and fixed this pass was English-language-visible; not locale-specific, not a translation defect, real regression coverage added) | `accepted` as interim localisation baseline (PR #111 merged 2026-09-21, commit `eca77d3`, CI green) — final 1.0 string freeze deferred until after E22/E23 and #115 |
| E17 signed/stateful update release | open | — | — | — | — | blocked until E15/E16 |

## Feature-complete gate checklist

Before E15 begins, this ledger must show:

- [x] final public identity and development→release namespace migration plan frozen — `MacDown 2` / `com.joncallim.macdown2`, ratified 2026-09-19 (`planning/MIGRATION_PLAN.md` D5). No namespace migration is needed: this identity has been the only one ever used, not a placeholder being renamed.
- [x] every planned macOS 1.0 feature through E21 implemented or, for E21 candidates, explicitly accepted/rejected — E00-E21 all closed; D2/Graphviz accepted, WaveDrom deliberately deferred (issue #46, closed).
- [x] previous epic evidence debt reconciled rather than silently waived — E12/E19/E20 residual gaps re-homed to E15's own scope (issues #13/#44/#45, closed with evidence) or filed as their own tracked issues (#86, #88) rather than dropped.
- [x] critical XCUITests actually executed on macOS 26 or explicitly `unverified`/blocking — genuinely executed (not build-only) for the first time this project has managed it: `MermaidPreviewUITests` (2/2), `D2GraphvizPreviewUITests` (4/4), and a full `MacDown2UITests` run (27/30, up from 15/30 before this gate's own investigation — see #88 and PR #90). The 3 remaining failures have precise, non-blocking root causes documented on #88, not silently left `unverified`.
- [x] text round-trip fidelity corpus executed — **closed 2026-09-19 (E15 pass)**: `TextRoundTripFidelityTests` (12 real file-round-trip tests) covers line endings (CRLF/mixed/bare-CR, never normalized), final-newline state, Unicode/emoji/CJK/RTL, large files, no-op save, and Save As; combined with `FileEncodingTests`' existing encoding/BOM/external-rewrite coverage, this satisfies the corpus issue #16 itself specifies.
- [ ] complete-product Release performance/memory evidence recorded where required — deferred to E15 (its own acceptance criteria: "Re-audit whole-app Release performance/memory with representative mixed technical documents and 20 tabs"), not attempted at this gate.
- [x] document-safety/recovery/external-change flows manually/automatically exercised — `ExternalFileChangesUITests` genuinely executed, 5/6 passing for real (the 6th's root cause is a native `NSAlert` sheet not registering under this headless automation environment, not a data-safety defect — see #88); the underlying data-safety fix itself (#59) has its own independent live-GUI verification from that epic's own investigation.
- [x] no P0/P1 remains; accepted P2s are recorded with rationale — none found during this gate's own issue audit (see below); open P2/P3 issues (#53, #63, #70, #79, #86, #88) all have recorded rationale and none block release on their own.
- [x] first-run/in-app UI scope is stable enough for E15/E16 finalisation — no first-run/onboarding UI exists yet to destabilize; E15 owns creating it fresh.

### Gate audit record (2026-09-19)

**Scope reconciliation (§1A)**: read `planning/epics/README.md`, `RELEASE_EVIDENCE.md`, `README.md`, all open/recently-closed issues, and recent PR history. No TODO/FIXME/HACK markers exist anywhere in `MacDown2/MacDown2` or `MacDown2/Packages/MacDownKit/Sources` production code (`grep` confirmed, zero results) — no silent residual-work markers hiding in source. Baseline re-verified directly against current `master`, not carried forward from a prior session's notes: package suite 1270/1270, app-target suite 160/160, Debug and Release builds of the app and `macdown2` CLI all succeed.

**Issue audit (§1B)**: every open issue at gate time (#16, #17, #18, #53, #63, #70, #79, #86, #88) reviewed individually. Disposition: #16/#17/#18 are E15/E16/E17's own tracking issues (not started, correctly open). #53 (legacy MacDown 1.x preference migration) is genuine, real, accepted post-1.0 backlog — MacDown 2 is fully functional without it; E17's own scope is explicitly development→release identity migration, not legacy-application migration, so this was never blocking. #63/#70/#79 are real, disclosed, non-blocking P2/P3 defects with clear reproduction and fix direction already recorded, appropriate for E15's UX/correctness pass rather than the gate itself. #86 (copy-as-SVG) and #88 (UI-test fragility) were found/filed during EPIC-21's own closure and substantially advanced during this gate's own investigation (see PR #90 — 15/30 UI-test failures reduced to 3/30, all three remaining precisely diagnosed as environment/test-design limitations, not product defects). **No P0/P1 found.**

**Public identity (§1D)**: `MacDown 2` (`CFBundleName`/`CFBundleDisplayName`), bundle ID `com.joncallim.MacDown2`, bundle-identity root `com.joncallim.macdown2` (CLI tool name, custom UTI namespace for TOML), document types use the public `net.daringfireball.markdown` UTI for Markdown (not a project-specific identifier) plus format-specific extensions for HTML/JSON/etc. Ratified as final per `planning/MIGRATION_PLAN.md` D5: this identity has been used consistently since `epic-00-implementation.md`, was never a placeholder, and no alternative was ever proposed anywhere in the repository's history.

**Not attempted at this gate, explicitly deferred to E15** (per its own stated acceptance criteria, so as not to duplicate work under a different name): text round-trip fidelity corpus (since executed — see the checklist above), whole-app Release performance/memory re-audit with representative mixed documents, first-run/onboarding UI (does not exist yet).

## E17 release-candidate refresh

On the exact release candidate, refresh this ledger again and add evidence for:

- clean signed/notarised install;
- stateful development/beta identity migration;
- repeated/idempotent migration/relaunch;
- Sparkle RC N → RC N+1 with representative state preserved;
- final CLI behaviour;
- E16 string-freeze compliance;
- final README/release/capability claims matching proven evidence.

The release candidate is not approved while any P0/P1 or required `unverified` gate remains.
