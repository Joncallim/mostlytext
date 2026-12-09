# Newer external revision during conflict resolution — 16 November 2026

## Owner summary

When the user chooses Use Disk Version, MostlyText first removes the old
recovery record. That asynchronous cleanup gives the file watcher time to
observe another disk edit. If local text and the conflict state are unchanged,
the current completion can install the older snapshot over the newer conflict.
The editor should retain the local draft and the latest disk conflict so the
user can choose again against current bytes.

## Current architecture and repair

`ExternalFileController.applyConflictResolution` owns the choice, recovery
cleanup and final model/editor publication. `FileDocument` carries the bound
URL, recovery lifetime, last accepted revision, pending external revision and
backing state. The existing post-cleanup guard checks only lifetime, text and
state. Keep this ownership path and require the same bound URL and disk
authority on return. Do not use `mutationGeneration` alone: harmless monitor
metadata transitions can advance it without changing the choice's source.
The initial monitor-snapshot await is also checked against the exact recovery
lifetime, last known revision, backing and encoding. A rotated lifetime with
the same URL, text and conflict state cannot inherit an earlier choice.

An older cleanup may remove recovery at the same mutation version as the
newer live draft. On a superseded choice, find the captured tab and recovery
lifetime even if the tab became inactive, advance its recovery version above
the removal fence, then persist its exact current text. A closed or rebound
tab is not resurrected. A failed persist for a retained inactive draft keeps
its retry action and warning; a successful persist of another tab must not
clear that retry. The extra version invalidates stale generation-keyed work
without touching editor text, selection or paint. No disk document bytes are
written by this repair, and no watcher policy changes.

On the accepted path, a stale versioned recovery removal can return
`alreadyAbsent` even while a newer recovery file exists. Reload-specific
cleanup verifies actual absence inside the recovery actor before publishing
clean state. A newer recovery record blocks the choice and retains the local
conflict. One metadata-only generation advance remains admissible, as
required by the existing conflict-close behavior; repeated advances require
a fresh choice against current state.

## Verification and boundary

Add a controlled disk-backed interleaving that observes a second external
revision during the held cleanup. It must fail against the current guard,
then pass with the old choice rejected, local text retained, the newest
pending revision retained, newest disk bytes untouched and the draft
loadable from its recovery file after the queue drains. Cover a newer recovery
file, a recovery-lifetime rotation during the first snapshot await, an inactive
dirty tab, a failed persist and cross-tab retry ordering. Run the existing
edit, tab-switch, recovery-lifetime and disposal controls, the seven external
controller matrix tests, complete CI and optimized Release checks.

The automated result does not close #12's interactive matrix, whole-process
idle-wakeup requirement or formal candidate gate. It does not establish #19's
historical parser trigger or #18's 50 ms full-path budget.

## Preserved first hosted failure

The focused Debug run at test commit `b2d981fec11f4eab02bb87e4b566e4aeab0add70`
([run 43742155894](https://github.com/Joncallim/mostlytext/actions/runs/43742155894))
compiled the actual app and executed 16 tests in four suites. The two new
durability assertions failed: an edit during cleanup and a newer external
revision both left the retained draft absent from recovery. The downloaded
`/private/tmp/mostlytext-pr284-red-debug/latency.log` has SHA-256
`85a748c115f37f823a694a1ef524b22ee48b2304d31196ae5e17957e21cfcb9c`.
This is a real failing-before product result, not a successful retry or an
unrelated build failure. The run artifact retains its result bundle. Final
source checks are recorded only after the repair is frozen.

## Preserved intermediate regression

The first hosted final-head Debug controller run on `7241682b912bd3942c680de32528b9e3b99b4261`
([run 43744533481](https://github.com/Joncallim/mostlytext/actions/runs/43744533481))
ran 21 tests in four suites and failed the ordinary Reopen-with-Encoding
control at `UseDiskVersionRaceTests.swift:94–95`. It returned `unavailable`
and retained UTF-8 instead of landing the Latin-1 reload. The downloaded
`/private/tmp/mostlytext-pr284-final-debug/latency.log` is retained with that
result (SHA-256 `caee57d06e3ee79de60f8181db1941160f04e06d8e5610a118dd1e3bbb66534d`).
The reload-specific absence check expected Cocoa's
`NSFileNoSuchFileError` (4), but `FileManager.attributesOfItem` reports a
missing path as `NSFileReadNoSuchFileError` (260) on this Mac. An independent
Foundation probe confirmed the exact domain and code. The repair now accepts
either Cocoa missing-file code while still refusing a present newer recovery
file. A focused locked-package run of both direct reload-cleanup controls
passed on the repaired source. Full hosted validation remains the merge gate.

## Delayed first recovery write after lifetime rotation

Post-merge [CI on `5fc750a6`](https://github.com/Joncallim/mostlytext/actions/runs/48358207236/job/148497198639)
rejected the draft readback after the snapshot-await lifetime rotation. The
current editor still held the local text and the disk bytes were unchanged.
The app regression used unordered UUIDs for both lifetimes. Production
renewals mint an ordered epoch through the recovery actor, and restored
sessions can still carry an unordered epoch.

A disk-backed control on that baseline forced the delayed first write from
an unordered epoch after a managed replacement had persisted. The old write
claimed ownership and made the newer draft unreadable in both the live and a
reopened buffer. The recovery actor now refuses an unordered epoch when it
knows a managed generation for the same document. The recorded current owner
can still write, and a legacy lifetime for a different document remains
valid. There is no ledger format change. The existing app conflict test uses
the production mint operation, offers the captured old draft after the new
draft is saved, and still checks the conflict, durable text and disk bytes.
