# Quit while Finder is moving an open document

## Risk and scope

The [sidebar protection](README.md) covers a rename initiated in
the app. Finder can already have moved A to B by
the time the file watcher reports it. The registered document
can still say A while the observed move prepares recovery. A
successful Quit in that interval would refer to a missing path.
A new tab store normally omits a missing clean file with no
recovery draft. Test that consequence directly.

The protection starts when the existing observer takes ownership.
There is no reliable promise before a change is observed. Do not
add a scan on Quit, guess the new name or change file permissions.

## Design

Keep the live window and its existing external-file controller
responsible for identifying any pending move. The coordinator already
checks whether it can publish the final session before capturing it
and again after writing recovery. Honor that ownership at both
points. An active move must be free to publish its own result. A late
callback from an earlier document, binding or closed window cannot
veto a new session.

A failed recovery step may still hold a matching retry after the
initial task returns. Keep the owner reachable then too. Retry
through the same serialized recovery path as the existing UI,
rechecking the current owner and action. Never let the Quit alert
start an unrelated action. A failed move must not imply that the
original name is still usable or that disk must be rewritten.
A cancellation must leave editing available.

## Regression plan

Move a real clean file after registering a window. Use the existing
observation and recovery callbacks to stop precisely before adoption,
including with a Quit save already waiting. Exercise clean removal
and dirty migration failures. Check the returned disposition,
publication count, old and new URLs, exact disk and draft text,
reopening in a fresh store and the ability to retry. Include a
dismissed or replaced owner as a control. Protect the existing
sidebar, Save As, cleanup, conflict and recovery tests.

### Deferred and superseded Finder observations

The first repair passed all 55 tests, including the four cases that
failed and a new Retry button used after its move finished. The
next review identified two different interleavings to exercise.

* Save As can publish B before it is safe to accept B moving to C.
  The file observer already requests another read. Sending that
  request does not mean the session can safely use B. Retain the
  current binding's protection until a matching observation arrives.
  The file watcher remains the source of fresh observations. Keep
  prior Save As recovery and normal document closure usable.
* A recovery action for B can fail before a second move to C. Retry
  must not adopt a missing B or a different file now using that name.
  Recheck the old destination before acting, outside the main actor,
  and revalidate the live operation after waiting. Never infer a
  rename from the name alone. Preserve the previous valid path if
  another name is only a hard link. A replacement recovery lifetime
  must keep any draft discoverable before fresh reconciliation.

Run the controls with ordinary delivery held so a late file watcher
callback cannot accidentally repair a stale session during the test.
Check fresh restoration and the actual files for both a missing name
and reuse by another writer. No new filesystem scope or background
polling is required.

### If the file changes after recovery has succeeded

The second review identified a difference between a failed attempt
and successful preparation followed by a changed destination. Try
one more rename, updating the file's timestamp and removing it.
Confirm the saved session and exact disk content, including a return
to the first destination. A stale clean result must not leave the
next recovery write at the same version as the removal. A prepared
dirty destination must not prevent a legitimate move back to the
same name. Preserve the rollback and retirement checks for other
writers. Do not clear unrelated recovery records to free the name.
