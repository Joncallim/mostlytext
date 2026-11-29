# Mounted split-view atomic reload check — 30 November 2026

## Question and current source

The protected UID 502 stage at `261007dfa` retained a line-150 cursor but reset
both editor and Preview to the top after a clean atomic file replacement. The
later Preview frame and scroll-owner repairs in PRs #358 and #363 are merged,
but neither was a protected pass-after for this exact file-backed sequence.
Current `main` at the start of this check is `5c009e6a166402acd4288a0692ffd9db4529b3a0`.

The narrow question is whether the **current mounted production controller**
still loses either pane's reading position when a clean file-backed document
receives an atomic replacement. This is a pre-implementation check, not a
presumed new product architecture or a claim about the historical failure's
cause. Any product change requires a current failing-before result and an
owning-path explanation first.

## Test boundary

`AtomicSplitReloadAppTests` mounts a real app window, text system and split
Preview with a file-backed 300-row Markdown document. It selects row 150,
moves both native scroll views away from the top, replaces the disk file with
same-length changed bytes at the same path, and feeds the resulting immutable
disk snapshot to the production external-file controller. It waits for the
current model, editor and parse session to publish the new text, then checks
selection, both offsets and clean state. The watcher event transport is held
to make this a controlled controller/layout comparison; existing FileCore and
UI tests separately exercise actual atomic-event detection. This does not
substitute for the protected installed-app pass or the whole #12 matrix.

The first public fixture had 300 headings, 23,099 UTF-8 bytes and UTF-16
units, SHA-256 `7cd9cb3fd8dbcba5988961c81d4b520d09113c50a6b711bfe08ed2e296c31cb5`.
Its same-length replacement was
`eda099bf74882459b225de2262acd315853ccbda5a7c953637e10e3306ef2a23`.
The [first hosted run](https://github.com/Joncallim/mostlytext/actions/runs/46295431729)
compiled, then failed before replacement because the heading outline also
overflowed and the fixture's unique-Preview-scroll precondition found two
scroll views. The other selected full-size Preview case passed. This is a
fixture setup failure, not a product reload outcome. The revised fixture uses
plain numbered paragraphs to leave the outline empty: 21,899 UTF-8 bytes and
UTF-16 units, SHA-256
`fbc93932020d480f9eec6e967d3f3a436af9c20bb86be2e0449367780a733677`.
Its same-length replacement is
`3efd2f00b39990b43d77c77998f6b42b6205b08e9702828013f7b0825c7e5105`.
The [second hosted run](https://github.com/Joncallim/mostlytext/actions/runs/46297035221)
reached the disk replacement. The full-size case passed again, but this case
timed out at the five-second fixture wait before checking offsets: the parse
session reported revision 2 and 21,899 published bytes but `isParsing=true`.
The current log does not distinguish current-source publication from stale
physical parse work, so it does not establish a scroll reset. Preserve this
first current-fixture failure. The next bounded check records each predicate
and parse-count timing separately; it will not treat a merely published parse
as quiescence or quietly extend a product performance target.

The [third run](https://github.com/Joncallim/mostlytext/actions/runs/46298951866)
showed the model, editor and Preview all publishing the replacement, parse
idle at revision 3 with two completions after 4.494 seconds, and editor offset
11,543 → 11,034. Its Preview offset shifted 10,880.5 → 8,140, failing the
75% floor by 20.375 points. This setup manually placed Preview at the
document midpoint *after* editor navigation, without going through a user
Preview gesture or the editor-to-Preview scroll-sync target. The reanchor
contract intentionally uses the editor's visible top source line, which may
not match that manually imposed Preview offset. This is a mismatched test
setup, not yet evidence of the protected bug. The final bounded comparison
lets the mounted editor navigation drive Preview through production scroll
sync and waits for both offsets to settle before replacing the disk file.

The [fourth run](https://github.com/Joncallim/mostlytext/actions/runs/46300774222)
is the current-source failing-before case. Editor navigation settled both
panes away from the top with five stable samples: editor 11,543 and Preview
10,946. The real same-path atomic disk replacement published the expected
text in model, editor and Preview; the parse was idle at revision 3 with two
completions after 6.089 seconds. The editor settled at 11,034, but Preview
shifted to 8,126, failing the 75% preservation floor. The separate full-size
Preview case passed. This demonstrates a present mounted split-view drift;
the protected old-stage reset to zero remains a distinct observation.

The ownership hypothesis is specific: `EditorTextSystem.replaceTextFromExternal`
sets a pending viewport and restores it in two deferred TextKit passes, while
`EditorView.Coordinator.scrollViewDidScroll` forwards *every* bounds change to
`DocumentEditorSplitView.handleEditorScroll`. A transient top line from the
replacement can overwrite `ScrollSyncController.lastVisibleSourceLine`, which
`reanchorPreviewAfterContentChange` then treats as the reader's anchor. The
repair suppresses those callbacks only during the programmatic replacement
and pending viewport restoration. The existing live-scroll observer cancels
that pending restoration when the user takes over, so real gestures continue
to forward. The same mounted case must pass after this change; no numeric
threshold, source fixture, timeout or Preview fallback is altered.

The [first PR #369 pass-after](https://github.com/Joncallim/mostlytext/actions/runs/46302871780)
failed: the editor settled 11,543 → 11,034 while Preview moved 10,946 →
4,181. The callback guard alone therefore does not fix the mounted drift.
A local follow-up experiment moved `lastVisibleSourceLine` below the
echo-suppression check and made a narrow package test pass. Independent review
rejected that change: same-block suppression is a sticky latch, so it would
also discard a real later editor movement within a tall block. Both
experimental changes were removed. The next comparison must observe the
actual source-line anchor, target block and Preview geometry before changing
that ownership contract.

Independent review of the first PR head found the 75% single-sample viewport
assertion too weak. The subsequent test revision waits for ten stable
post-reload samples, permits at most 5% pixel drift on this same-length
fixture, and compares the editor's visible source line within two lines.
This review correction strengthens the original criterion without changing
the disk fixture or render implementation.

The [first trace run](https://github.com/Joncallim/mostlytext/actions/runs/46305493873)
failed the stronger *pre-replacement* settlement requirement: the Preview
reanchored to the same block three times before the five-second fixture wait
ended, leaving five rather than ten consecutive stable samples. Its last
pre-replacement editor/Preview offsets were still 11,543/10,946; it did not
reach disk replacement and supplies no repair verdict. The independent 1 MiB
Preview case passed, recognizing the first viewport after 2.611 seconds and
the replacement after 5.078 seconds. Keep this setup failure distinct from
the earlier current-source and first-repair failures. Extend only the fixture
settlement wait to 15 seconds, retaining ten samples and the 5%/source-line
assertions; this is not a performance-budget change.

The [second trace run](https://github.com/Joncallim/mostlytext/actions/runs/46307724900)
passes both selected Release cases after that setup correction. On the split
case, the editor/Preview settled before replacement at 11,543/10,946, and
after replacement at 11,034/10,946; the editor's top source line remained
294. Model, editor and Preview held the new bytes; parse revision 3 was idle
after 5.228 seconds. The first Preview viewport of the independent exact
1 MiB case rendered after 2.022 seconds and its replacement after 2.577
seconds. These are hosted mounted results, not protected installed-app proof.

The retained anchor was already line 294 throughout the trace, so the
uncommitted explicit-restoration callback hypothesis is rejected and removed.
The first guard's earlier failing run sampled an intermediate layout state;
the stronger post-layout settlement changes the verdict. A strict A/B run on
the same fixture and settle rule without that guard is still required before
crediting the guard as a product repair.

## Verification and decision rule

Use the existing optimized Release mounted-Preview workflow on a hosted macOS
26 arm64 runner. Retain its first outcome and exact build/fixture identities.
If current source passes, this is scoped pass-after evidence only; keep #12's
full matrix and formal-candidate rows open and do not merge a tests-only PR.
If it fails, diagnose the observed reset and repair it with a deterministic
failing-before/passing-after case in the same substantive PR. Preserve all
earlier outcomes and rerun the affected Release and required hosted gates.

The first local non-launch build used a generic macOS destination and failed
while compiling x86_64 tests against arm64-only package modules. The second
explicit arm64 build still failed before test-source compilation because the
Release package modules were built without `ENABLE_TESTABILITY=YES`. The third
build reached app tests but lacked `RELEASE_PREVIEW_PROBE`, which the existing
mounted Preview fixtures require. Those three configuration failures are
retained under `/tmp/mostlytext-atomic-split-*.log`; none is a product or
mounted-test outcome. The fourth compile, with arm64, testability and the
workflow's Preview flag, passed `build-for-testing` without an app launch.
