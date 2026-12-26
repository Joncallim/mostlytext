# Saving a draft after a failed restore

A damaged recovery file must leave the saved session available for a
later launch. Once the draft is readable again, a background save must
let an explicit save finish. A second change to the draft or its
underlying file must still invalidate an unsafe retry. Keep the single
session writer, its two attempts and the existing 300 ms delay.

## First failure

[The first full app run](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8090956303)
at `d4a44989` reported one failure in 1,060 tests. After an unsaved-only
restore the last explicit session save returned false. The same Debug
test in a foreground guest passed both arguments in 2.590 seconds.
The hosted log has no rejection flags. It cannot prove which competing
operation ran on that machine.

## Reproduction

[Controlling the order](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8091652827)
reproduced that failure in both full and unsaved-only restore. The
experiment used a local Swift Testing entry point, the real windows,
the real file watcher, the real recovery store and the existing
callback between writing recovery and validating the session.
The startup test changed only the order in which work finished.
It never requested an extra disk read or changed the draft.

1. The user has `unsaved` open over a file containing `on disk`.
   After the unreadable recovery payload is repaired, the explicit
   writer captures generation 2.
2. The initial observation of the unchanged disk revision arrives
   while recovery is in progress. Dirty reconciliation advances the
   generation to 3 and schedules a save. Both rejection flags are
   true. The explicit writer correctly captures generation 3 again.
3. If the retry finishes first, it succeeds. Holding it through the
   timer lets a third capture write the same generation. The retry
   fails with only the superseded flag set. The stored tab, recovery
   lifetime, recovery text, disk bytes and editor text still match.

The [earlier publication review](../session-publication-interleaving-2026-11-01.md)
explains why a real second observation must remain a refusal.
Two consecutive monitor refreshes produced two changed generations
and two superseded captures on both branches.

## Repair and regression design

Reuse the [session timer and explicit writer ownership](../redo-recovery-2026-12-24/README.md)
from the editor work. Give a timer that has not yet captured a session
a chance to yield while an explicit writer is present. Retire the
request after verified publication. Preserve real document changes,
cleanup barriers, typing deadlines and the existing handling of
uncertain command replies. Leave the disk comparison, recovery
identity, close rules, retry count and watcher enabled.

Keep the watched file in its own directory. A temporary session
replacement in the parent of the test document would itself send
another directory event. After a failed read, still require the
original session bytes, the original tab and the exact dirty draft.
Acknowledge a fresh monitor read for the active binding, file,
request and revision before checking the quiet save. Verify a
changed tab setting on disk so that reading the prior session
cannot pass for a new write.

Also make a save compete with a real monitor observation. Hold
the retry across the timer and require exactly two explicit captures
and one rejection. In the other case change the generation again
while Quit owns the writer. Require two rejections, unchanged
session bytes, the intact draft and a successful subsequent save.
An expired observation deadline is a failure. The proof must
preserve the autosave and rejection paths even if the quiet case
passes.

Run the affected restore and publication controls first, then
the related command, selection and recovery cases in the guest and
the required hosted checks. Keep signed launch and Quit testing
on the release checklist.
