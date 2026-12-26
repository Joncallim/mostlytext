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
