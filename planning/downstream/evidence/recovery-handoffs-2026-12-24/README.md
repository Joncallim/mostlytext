# Protect drafts when another file change follows a failed save

## What this protects

A person who saves a draft under another name or moves it in Finder
must still be able to recover the draft, save again and close the
window. The app can finish writing a file before it finishes recording
which file to reopen. Another move during this gap can strand the only
way back to a draft. Finish the outstanding handoff while that window
still owns it. Keep the recovery link if the shared session cannot be
confirmed. The main risk is retiring a draft or allowing a different
window to publish an incomplete session. There is no change to file
replacement, overwrite consent, the recovery format or release policy.

## What failed

This amends the [editor recovery design](../redo-recovery-2026-12-24/README.md)
for [#17](https://github.com/Joncallim/mostlytext/issues/17) F01, F20
and F23, [#12](https://github.com/Joncallim/mostlytext/issues/12)
and [#8](https://github.com/Joncallim/mostlytext/issues/8).
Live main was `411216c05135fa01ac3517c6d3d6fe731b81de57`.
The combined editor branch at
`093681f7b6a664e18d10bf33b5a9bf26424bab84` includes the newer session
writer and Save As guard. The independent review of local tree
`6118d663` identified assumptions outside the original single-edit checks.

* The global session is the record of all windows. A native window's
  private tab store uses a deliberately empty writer. A successful
  local call cannot authorize removal of a recovery redirect. That
  redirect connects the saved document identity and recovery lifetime
  to the new draft until the global session includes the new name.
* Finishing a file write does not mean the new session was published.
  Retry must still find the source or its successor even if the user
  chooses Save As again. Reserving B forever after A → B → C can
  also prevent a later session update or close.
* Two windows awaiting only confirmation can each block the other's
  retry. A pending removal, a draft awaiting persistence and an
  unadopted replacement are different. They still need their owners.

### First run

`6d15efc1f9238fef2084c14d3167f814c1b9ddff` adds regressions only.
Select `WindowCoordinatorSaveAsPublicationTests` serially in the
[disposable app test host](../redo-recovery-2026-12-24/README.md#combined-application-checks)
on macOS 26.6.2, Debug. This uses real files, the regular model
factory and its global session writer with controlled store refusal.
Deliver the observed move explicitly to the same controller operation
that handles Finder moves. To check restart, copy only the durable
session to a new tab store with a fresh recovery reader on disk.

Six test functions ran. Both original controls passed. All four new
functions failed with 33 assertions across their cases in 5.099 s.
These are consequences of the failures below, not 33 distinct defects.

| Journey | Observed before the change |
|---|---|
| Refuse A → B, save B as C after writes return, with and without a later edit | C had the right bytes. B remained reserved and later edits could not publish or close. |
| Save X as Y in another window, with one or both session writes refused | Each Retry waited for the other window. Neither could close. |
| Move a dirty file A → B and inspect the session immediately | Even with writes allowed the session still named A. On refusal the link to B was gone. Both restores missed the draft. |
| Move B in Finder after a refused A → B | B remained reserved, the session was absent and Close stayed blocked. |

Archive SHA-256
`51dd1a34268cac3e3326c12bf4d7185c873853092faf05d8871dc6c4b9cc343b`.
First run log SHA-256
`e6eb2a9c36f61692a0d9a18db63efa23b1020bbbb2e6b99018f7a508d9dbc43b`.

## Ownership and sequence

1. Keep admission in `WorkspaceModel`. Before the next identity
   change, settle only a pending publication for this live destination.
   Match the document identity and recovery epoch, the identifier for
   this particular opening. Reuse the recovery retry steps to protect
   newer edits, publish, acknowledge the link and retire the source.
   Prevent concurrent replay. Keep work for unrelated or already
   retired sources separate. A failed attempt retains the notice and
   retry. Never clear a queue merely because a new path was chosen.
2. Keep multi-window publication in `WindowCoordinator`. An explicit
   destination publication may include a peer whose only remaining
   work is publication of its already adopted, live destination.
   Check that its actual tab participates and recheck before commit.
   Its own retry still owns cleanup. Preserve the barrier for general
   autosave, Quit, piped input, launch restoration and incomplete
   work. Every dirty peer must survive the normal recovery check.
3. Use `TabStore`'s verified rename publication from
   `ExternalFileController` before acknowledging a move. The window
   factory supplies the coordinator. Without a host use the verified
   local store. Confirm the published destination is still the
   intended one. A refusal leaves the redirect for restart. Keep
   sidebar and observed moves from taking the same lifetime away from
   unresolved Save As. Recheck operation identity across suspension.

All state transitions remain on the main actor. Existing file and
recovery operations retain their asynchronous owners. Check before
writing and after waiting. Keep an older attempt from consuming a
newer registration. No polling, new service or file format. Work is
bounded by open windows and outstanding recovery records. A failed
write must never trigger an unbounded retry. Continue to use the
existing local, accessible and translated Retry and Save As controls.
Preserve exact Unicode, line endings, selection, undo, file identity
and conflict state. No broader filesystem grants, new resources,
network access, export, update or signing changes.

## Verification and limits

Keep the failure above. Exercise refusal, successful readback, a
changed draft, overlapping actions, another pending cleanup, a closed
window and restart. Check bytes, epoch, reservation and close, including
the negative cases where a link must remain. Run targeted Workspace
tests and affected native app selections in Debug and optimized
Release. Review the changed boundaries independently, then verify
the integrated source and required hosted checks before merge.
A controller test cannot prove the end-to-end behavior of Finder
notifications, a physical crash or the final signed candidate.
