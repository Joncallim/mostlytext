# Close before the first recovery write

This amends [E18](../epics/EPIC-18-external-file-changes.md) for
[#12](https://github.com/Joncallim/mostlytext/issues/12) at
[main c7e2e0fc](https://github.com/Joncallim/mostlytext/commit/c7e2e0fc679329d14e3c3d7aeb831d617a87282f).
[Release hardening §12](../RELEASE_HARDENING.md#12-test-evidence-and-flakiness-policy)
applies. This is a data retention failure. Keep signed acceptance open.

## What a user sees

Open a clean file in Split, delete it externally and request Close as the
change arrives. If the document becomes unavailable during close, keep
the live text and offer the normal choices. Cancel and save elsewhere.
The saved file must contain the original text. Closing the earlier clean
copy must not leave a draft that can later take over recovery.

In the private build 9 VM the request to close followed deletion within
175 ms. This bounds input, not the monitor's internal phase. The save
sheet appeared. Both Cancel and Save As worked. All 5,600 bytes matched.
The original selection at UTF-16 offset 2,384, length 3, and row 150 were
restored after restart. However, the old lifetime's empty retirement
marker had modification time 1798549142.993424, followed by a draft for
that **same** lifetime at 1798549143.416234, then the renewed lifetime's
draft at 1798549143.506782. The first draft survived both Save As and
restart. There was no observed loss of text.

## Ownership and design

The controller drains pending work before retirement. A change can still
arrive during the await. The workspace renews the open tab against its
live contents. The file owner must enforce retirement independently of
those callback timings. A clean tab can retire before ever claiming its
first recovery file. The earlier interleaving test wrote a different,
newer file first, incidentally moving the global limit past the old key.

Keep ordering within the FileCore recovery actor. When marking a managed
lifetime retired, advance the existing global generation floor to at least
that generation in the same atomic ledger write. Drop the live exemption
only after publication and before the fallible diagnostic marker. This
blocks the delayed writer even after restart or marker removal. The
current owner still wins. Only an authorized owner may set the document
floor. Raising it for an unused key could reject an earlier, still live
first edit. A restored session explicitly adopts a live tab. A delayed
callback cannot grant itself that authority.

A ledger error must leave an uncommitted retirement retryable. A later
marker or removal error must stay visible without reopening the retired
lifetime. Keep legacy identifiers, staged redirects, adopted sessions,
selection, monitor timing and session format unchanged. No directory scan
or sweep of existing drafts. Recovery material may still be needed.
The common retirement still writes the existing ledger and diagnostic.
The failed-close path below may also write a recovery redirect and
verify the updated session. Keep UI strings, permissions, export and
dependency versions unchanged. If the controls fail, hold the candidate.
A rollback must preserve every pending redirect and recovery file.
No on-disk conversion is required.

## Native close and failure handling

Review identified two cases that a storage-only fix would miss. A failed
marker can leave a window open on a committed retirement. A late missing
file write can replace the actual Save As choice with an obsolete Retry
notice. Exercise both orders between retirement and the decision to close.
Use the real ledger, a blocked diagnostic path, the native controller and
a close delegate that keeps the window visible. Inject the unavailable
observation directly to isolate ordering from the OS event stream.

If the exact old lifetime is already fenced when cleanup fails, keep the
tab open, renew the live document and give the workspace the old cleanup
obligation. Block closing and session replacement during cleanup, retain
the working text and direct Retry only to the old record. If retirement
did not commit, preserve the existing retry-to-close behavior. A persist
refusal for a fenced key must not displace the live document's notice.
Recheck the tab after awaits. A real write failure on the live key still
needs its own retry. Preserve existing successful-close and stale-operation
checks for edits, composition, Save As, folder moves and window changes.

## Crash recovery before Retry

At `a48dd3a9` both native cases failed with eight assertions. They passed
after `4adc3748`, but reopening by the **new** identifier missed a second
problem. The stored session still has the old key. An independent check
from that actual session after deleting the file failed 22 assertions
across the missing document and subsequently edited document. A fresh
process dropped the tab before Retry, after refused publication and after
a retry that had only removed the old key.

For a committed failed close, register the exact renewed tab with its
previous identity. A clean tab has no draft. Reserve that edge in memory
when minting the successor. Its first write checks the old retirement,
exact identity, newer generation and absence of any other owner or
redirect. Write and read back the new bytes, then atomically establish
the owner and redirect using the existing migration ledger. Keep the
reservation on failure. The previous session now resolves the successor.
Keep normal Save As, restore and ordinary first-write admission separate.

Workspace Retry must securely publish the live destination through the
existing session owner before releasing the exact source and confirming
that edge. Refusal retains the route and blocks close. If no draft was
needed, disarm the reservation after the same verified publication so a
later edit cannot recreate it. The new work is confined to exceptional
cleanup and the first draft of a retained tab, with one existing-format
redirect at most per such handoff. There is no scanning for similar
names or for the newest unreferenced draft.

## Verification

The original locked Debug tests at the baseline plus the new cases
failed with 17 assertions across three tests. They deliver the first
save after retirement, with and without restart or a physical marker,
inject failure on each side of ledger publication and protect a different
current owner and independent document. A refused save alone is insufficient.
Inspect exact and legacy reads, the physical file, the renewed writer
and final cleanup. Include the existing migration, session, marker bound
and close tests, then repeat the deletion and Save As path in the VM.
Keep development builds distinct from the signed candidate.

## Competing tabs and a Save during Retry

When another lifetime owns an unsaved draft, retain the pending
reservation. A clean, older owner from a prior launch is different.
Require the older generation, no live writer, no incoming or outgoing
redirect, no pending mutation and a verified absent file. Opening the
same filename must never authorize deletion of someone else's draft.

An in-place Save can finish with either a removal or a persist still
pending. Let the paired handoff settle that exact debt only after the
latest text is safe. Guard each side of the asynchronous reservation
against an active writer for that tab, including a tab in the background.
Cancel only the unpublished reservation if the tab or writer changes.
Keep the close Retry visible after a successful Save.

The held-writer regression at `c0961e2d` failed nine checks. Retry
changed keys before the write finished. A successful write lost its BOM
choice in the model and the next Save saw its own bytes as an external
conflict. A refused write lost its error. A separate successful save
hid the outstanding close Retry. Check the actual disk bytes after
both saves, the error on refusal, intervening edits, draft and session
after retry. The test uses a publication barrier, without a sleep.

## Save As and the visible Retry

When another window still owns a draft, a failed close may have to wait
before it can allocate a new recovery key. The recovery notice offers
Save As. That *single* command should present one destination picker if
it successfully completes its own handoff. The old key must never
authorize the new save. Bind the result to the exact old key, buffer
and newly published key from the same replay. Admit the successor only
in the same active tab with the unchanged payload and the two expected
generation advances. Keep the original reservation alive through the
picker and drop both keys when the command exits. Reject replacement,
further edits, a lost reservation, another active tab or a refused
publisher. A cancelled picker leaves the draft unsaved.

An unresolved close prevents the window from closing. A newer failure
takes precedence while it is visible. Clearing or dismissing that failure
must reveal the outstanding close Retry. Do not replay the dismissed
save, erase a newer error or make an ordinary dismissed notice return.
Completing recovery removes that fallback. Reuse the existing UI and
localized message. Test actual encoded bytes, a counted picker, refusal,
cancellation, supersession and both error orders.

### Results for the first Save As and the close notice

Two regression tests at `b0bb06c8` reproduced five failed assertions.
After another window released the document, the first Save As silently
skipped the picker. Either dismissing a later encoding failure or making
a successful in-place save could also leave the window blocked without
a Retry. With the handoff and notice changes, all seven cases passed in
Debug. A ready save wrote the expected bytes, cancellation left no new
file, and edits, another tab and a refused handoff stopped the command.
Both ways of clearing the encoding failure restored Retry until cleanup
succeeded. The same 61 localized messages still use their existing paths.
These tests use a controlled destination picker and recovery publisher.
They do not establish acceptance of an installed app.

### An external conflict can outlive its alert

A conflicting Save is reported through the external file controller.
After Use Disk that alert is gone and the document is clean. The model
can still hold the conflict error for other consumers. If close cleanup
is waiting, the recovery notice must continue to offer Retry when no
higher priority notice is displayed here. Preserve the conflict report
and the precedence of every visible error. Keep the existing labels and
actions. Do not start another save. Check a mounted notice before and
after Use Disk, then check that successful recovery removes the action
without changing the external bytes.

The first test build caught an obsolete local variable in the fixture.
The corrected mounted regression at `c770492b` saw Retry before Save,
resolved the conflict with Use Disk, then failed at the missing button.
It still confirmed that explicitly retrying the cleanup unblocked Close
and left the exact decomposed Unicode and CRLF bytes intact. The view now
uses the existing cleanup notice as its fallback when a close is pending.
The model still reports its original conflict to other consumers.

## Closing during an edit, Retry or Save As

A successful retirement alone does not mean the window closed. If
the user edits while closing, both a direct close and a retried one
must keep the live draft reachable from the session on disk until the
coordinator verifies its new identity. Test with another window present
and session writes refused. Edit twice, remove the original and restore
a copy of the frozen session in a fresh recovery store. Only after the
session accepts its new identity can the redirect be released.

The first mounted control at `ccd1d89f` lost one of two tabs in both
orders. The former key could not find the later Unicode and CRLF bytes.
At `94479838` both orders passed along with the other 53 tests in that
run. The external monitor still owns a refused draft write. Session
publication independently secures the current draft before acknowledging
the old key.

Three further controls at `7d3bbf37` exposed separate retry problems.

- Typing after a failed write left Retry targeting an older revision.
  Resolve the latest dirty text only on an explicit retry after earlier
  work drains. Match the exact buffer, document bytes, epoch and monitor
  binding. Keep move rollback on its own path.
- A second close could replace a reservation that the first was still
  installing. Do not replace the held request. Recheck its ownership and
  payload before publishing a replacement from the live tab.
- An in-flight Save As can adopt a new file while close waits for the
  writer. A verified Save As owns that handoff. Defer the old reservation
  while the session or redirect awaits confirmation. After both succeed
  the old tab no longer needs a successor. A failed final retirement keeps
  its own retry. Check both immediate acceptance and a refusal followed by
  Retry, including the saved bytes in both files.

These controls use a disposable profile and injected store failures.
Repeat the actual missing-file close and first Save As journeys in the
next signed app before considering it for distribution.

The destination can also refuse its first draft **before** its tab is
adopted. At `78894159`, Retry replaced the source key while a separate
draft owned the destination. After that owner released the file, Save As
could no longer locate the original tab. Defer the close reservation on
both sides of adoption while that exact Save As remains pending. Keep
the failure visible. A refused write is not evidence of durable edits.
The control checks the other owner's bytes, edits again, releases the
destination and verifies recovery from a fresh store after Retry.
