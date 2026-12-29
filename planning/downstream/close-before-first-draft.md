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
No new disk writes, UI, permissions, export, dependency or language changes.
If the controls fail, hold the candidate and revert the isolated ledger
change. No on-disk conversion is required.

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
