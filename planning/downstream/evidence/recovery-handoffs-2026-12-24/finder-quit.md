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

## Reproduction and first correction

These are mounted Debug tests in the protected macOS 26.6.2
guest with real documents, the app window's controller, its
termination writer and a fresh tab store backed by the same session.
The guest process stays alive to inspect a refused Quit. The first
controls stop watcher delivery and supply snapshots read from the
actual renamed files. The move happens on disk before delivery.

At `0810ccbb`, the [first four
cases](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8088986354)
all reproduced a false success. The first local host used an
earlier input list and selected zero tests. It cannot tell us
anything about the bug. With the correct list I verified all 128
inputs, including both new functions in the loaded library.

* While adoption was waiting, Quit wrote A again whether the
  move began before Quit or during its recovery wait. Cold
  restoration omitted the tab.
* A failed recovery removal likewise lost a clean tab. After a
  failed dirty migration, the text survived under A instead of B.
  The destination bytes survived in all four cases.

At `7d907f9f` the termination writer checks the registered
window's current binding before capture and again before committing.
Retry for a recovery refusal goes through that observer's queue,
with the captured destination lifetime and registered owner checked
again. A button from A to B cannot take over the next B to C retry.
All four original cases passed along with their controls.

## When another move arrives

The next review distinguished a deferred read from a completed one.
It also identified a different case where a **second move happens
before the first retry**. At `22bf49b8` all three examples failed.

1. During Save As to B, Finder moved B to C. The editor deferred the
   observation as designed, then removed the protection when it
   requested a new read. Quit wrote B before the reply. Restoration
   opened zero tabs.
2. A failed cleanup for A to B left a Retry button while Finder
   moved B to C. Retry used the earlier snapshot. When B was absent
   the tab disappeared. When another writer created B, reopening
   showed that writer's text. The files on disk were not overwritten.

The second host list has 129 inputs. The Finder tests moved to
`WindowCoordinatorSaveAsPublicationTests+Finder.swift`. The earlier
tests and the helper to reopen a fresh session are still present.

At `916ac72c` Quit waits through delivery and Retry checks the
destination revision off the main actor. After either the first
attempt or Retry, check again before adopting the name. The held
cases passed. At `e873c5d7` four cases also ran with real watcher
delivery. These used both clean and edited tabs, with and without a
different writer reusing B. All four reopened at C with the right
text. They neither forced a refresh nor supplied a move observation.

## Changes during the recovery write

At `1e99270d` both tests for a destination changing **after**
successful recovery preparation failed.

* Removing B left a clean A in the window. The missing-file
  observation tried to save its text at a version already used to
  remove the previous recovery. There was no draft and Quit failed
  twice. Advance the surviving document beyond that removal.
* Changing the timestamp on B, or moving to C then back to B, left
  the first unused recovery at B. The new move and Retry both
  refused to displace that owner. The fix returns the unused copy to
  the surviving tab under its new recovery identity, using the same
  checked migration operation. Only a verified session write can
  release the redirect from the old session.

These cases passed at `904fe9b3`. A review raised the question of
what happens if an edit lands during that return. At `b6f4c43d`,
the test held the result of a real recovery write, edited that
same tab and wrote the new text. Session writes were deliberately
refused. A fresh tab store did not recover the latest text from the
last verified session. A second control refused the return once.
In both cases a subsequent valid move and Retry remained blocked.
Neither changed the disk bytes.

At `1bde38bd`, 76 tests passed. The controller keeps only the
previous and proposed identities for a refused return. It uses
the editor's latest text on the surviving lifetime and checks
that the previous route still points to this attempt. A fresh
session can follow the two recovery links while session writes
remain unavailable.

Two more cases failed at `9e29a7aa`. Failure of the **first** write
on the new lifetime lost the cleanup step, even after a successful
Retry. If A came back with the draft already on disk, an earlier
failed return could also block a move to C. Register the obligation
before the write and only release the old copy once the clean move
has published. At `49e720e3` all four interruption cases and the
rest of the selection passed.

At `4b714b26` the fifth interruption case allowed the clean move
but refused its session write. The previous session recovered
the draft as required. After session writes resumed, a new edit
at C could no longer move to B. The previous B copy was still
reserved. Keep a record of that exact pending cleanup. Only the
verified session naming the same destination and lifetime can
hand it to the existing recovery queue. The session commit
remains synchronous.

## Final Debug controls

At `ad558cb4`, [136 tests in 15 suites](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8089782392)
passed with no skips on macOS 26.6.2 (25G83). The last five
interruption examples cover a later edit, refusal to migrate the
draft back, refusal to save the first renewed draft, a clean file
returning and refusal to save that return's next path. For the
last example the old session must still recover the draft. After
the successful session retry, the test drains recovery, verifies
that B no longer has its old draft or redirect, edits C and moves
it back to B. It checks both the restored edit and the unchanged
disk bytes. The tests for Quit are in the Close extension. The
other move tests are in the Finder extension. Both extend
`WindowCoordinatorSaveAsPublicationTests`.

The independent source review covered the changed owner and the
recovery queue. It found no further blocker in those orders. The
tests do not cover sudden process death before queued cleanup
runs or another write failure during that cleanup. They do not
replace the signed app's manual Finder and conflict checks.

* Commit `ad558cb422d61ef8e151ce5e98056f6e8b03653a`
* App source tree `91933a63e5e1f6b62e4e33d44ea1d4a8730d4205`
* Mounted Debug archive SHA-256
  `6111ef2d2b3603866b65b8c766fce0804afba87421b6ba485527583f3cf9ba30`
* Loaded Debug library SHA-256
  `20b48f8dd358c954c68c6d15a8ca972a0ef5c1bbb01636098e87ff53d943dbce`

The log digests include the original outcomes. Each count is
Swift Testing's method count. Parameter combinations belong to
that method. The zero-method run is invalid.

| Revision | Outcome | Methods | Failed assertions | Seconds | Log SHA-256 |
|---|---|---:|---:|---:|---|
| `0810ccbb` | Wrong input list, no coverage | 0 | 0 | 0.001 | `47250801a7b533fc689f5abe6a67cdb1ee60804a4c66b1b13d8bd7da0b5b0406` |
| `0810ccbb` | Failed, four examples | 2 | 20 | 1.972 | `b6b3a2f3d09a693cb1b72516f9ce479d49cad275d451fb0ded133f4ca6196ecb` |
| `7d907f9f` | Passed, initial repair | 55 | 0 | 39.833 | `9009fb201845036a8c43c07c6102b60b72f908b5e148070ec5600a7102ad7607` |
| `22bf49b8` | Failed, three examples | 2 | 11 | 1.444 | `3dd7dc7053182edfd3b6f93d67bd3c1aa3866a3c040eec7314ea3e4cb5f7edcd` |
| `916ac72c` | Passed, check the new file again | 72 | 0 | 110.292 | `6993b5d34647c6abaaf5b90f187e92496f8b8eb3dce43b85e5127d574b79175d` |
| `e873c5d7` | Passed, four real watcher examples | 1 | 0 | 3.659 | `a4fa4c602df8e770eb89c1de1c4f84c5dd1ac32aa52c3ac8fbc9e81fc1a7ab1c` |
| `1e99270d` | Failed, three examples | 2 | 11 | 2.492 | `aa4a652d9c625511390676a655abbd12c8ac46497edacc39c9e4c4d6eaa892f2` |
| `904fe9b3` | Passed, recovery after a change | 75 | 0 | 51.907 | `cf9057c168d31a335cd4b47af86b4574280fe35dbed55f2d3424e327ca9bde35` |
| `b6f4c43d` | Failed, two examples | 1 | 8 | 2.499 | `1f323f3a044f77e82b01cedad6f1906d8a268a2f0e9a8e6bff8cf491486ec8dd` |
| `1bde38bd` | Passed, latest text and refusal | 76 | 0 | 51.572 | `2f6035443b4c0db0a6aa46d46e8053dd4ec30804968f7bca095ab0bd91af3f67` |
| `9e29a7aa` | Failed, two of four examples | 1 | 6 | 4.475 | `4c0dfd0813af22878ae97194f7ae635f51ec7e120846eb335a5319c14d8f00d9` |
| `49e720e3` | Passed, all four examples | 76 | 0 | 55.672 | `d8f21f0e5556838ef517c9f52991cd5858855986a9b52f33995752f8c648f92a` |
| `4b714b26` | Failed, one of five examples | 1 | 3 | 20.119 | `191182f1e132362fc98f35ccce6e1d8b65486a507223b2eef0cb5e8edaba6885` |
| `ad558cb4` | Passed, all five and wider controls | 136 | 0 | 227.407 | `c07ad49e63be8276c8bdc7032d829c48957c56f88a5f37a96022748651f4d676` |
