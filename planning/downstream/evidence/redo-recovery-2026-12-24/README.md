# Keep the saved selection with the document after Redo

## Owner summary

After Undo and Redo, reopening a saved draft could select an older
character. Typing immediately would replace that character. Keep the
saved caret and selection in step with edits while the window is
already marked as changed. Reuse the app's existing session writer.
Do not add a second writer, a new file format or a timer that fires
when nothing changes. Preserve normal Quit, draft protection, input
in progress and every older publication refusal.

## Reproduction

[Issue #17, 24 December](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8028270746)
records the ordinary app, exact input and output identities, first
finding and the two controls. The combined app used the session code
at [05c522e7](https://github.com/Joncallim/mostlytext/commit/05c522e7ed3d2b39bb7466557015b8be38690642).
This corrects the interaction of the [E04 selection handoff](../../../epic-04-implementation.md),
[E22 primary selection](../../../epic-22-implementation.md) and #17
session publication and recovery ownership (F20 and F23). Preserve
[release hardening §12](../../../RELEASE_HARDENING.md).

1. In a fresh disposable profile, open the file below with one final
   LF. In the first heading remove and retype its separating space,
   insert `trace ` and save. Undo, wait for the save of the draft,
   then Redo. Do not press Save again.
2. The screen showed one caret at UTF-16 offset 9. After at least 38
   seconds without further input, disk and draft both contained the
   edited 75 bytes but the session still selected one unit at offset 2.
3. Copy the app state while quiescent. A normal Quit and reopen put
   the caret at 9. Relaunching from the preserved pre-Quit copy selected
   the space at 2. Typing **v** produced `##vtrace Section 00000`.
   Undo and Save verified the original edited bytes. This was a copy
   of persisted state, not an induced crash. A prior large-file
   observation with an intervening activity gap did not establish
   whether the session could catch up by itself.

```markdown
## Section 00000

Paragraph 00000

## Section 00001

Paragraph 00001
```

## Correction and limits

Window document observation already wakes after a mutation. Changing
the title, URL or edited flag schedules the global session writer.
Typing, replacing a selection and replaying an edit from dirty to
dirty can change the document generation without changing those
fields. The local tab writer protects the recovery bytes but has no
authority to write the global selection record. An already published,
in-bounds range is still a valid selection in a later document.

Use the existing registered-window observation to notice changes in
the dirty document's lifetime and generation, including conflicts.
Schedule a fresh global snapshot when this changes. Keep title and
represented URL updates confined to actual title and identity changes.
Do not write synchronously during typing or react to selection-only
moves. Coalesce rapid changes through the existing delay. An
unchanged observation must be inert. Preserve explicit publication,
termination's ownership of its lane, generation checks, cleanup
barriers and the last good record on failure. The existing capture
must still reject provisional input and take only the committed
primary selection from the matching document.

This is an eventual update after a pause in editing. An interruption
before the session writer completes can still see the previous
snapshot. It is not an atomic transaction across recovery and session
files. No additional text, credential, source or personal path is
stored. No network access is added.

## Publication order

Independent design review identified a starvation case. Restarting a
timer on every edit would keep pushing back the initial record for
a new draft. Reuse the existing 300 ms task and preserve its original
structural deadline. Only a timer waiting on later edits can slide.
A suspended writer must validate its own document generations as
before. A dirty edit that arrives while it waits requests one follow-up
if the snapshot loses that race. A successful live snapshot satisfies
the request, including one made during explicit Save As or rename.
Wait for outstanding explicit publishers to finish before starting
an edit-only write. Leave Quit's cancellation, drain and bounded retry
in charge. Never spin after a recovery or publication failure.

A window with unresolved cleanup still blocks the global record.
Remember a waiting edit and observe the cleanup transition, including
success in another window, without polling. Do not revive a timer
retired because a refused stdin publication left an uncertain file.
A genuine subsequent edit may arm a new timer. Hidden stages and
closed controllers cannot request a refresh.

## Verification plan

Run a failing-before regression with a real controller, workspace
and editor, isolated state, and the app's scheduled save. Verify the
second dirty generation, clean and dirty selection, recovery text,
no duplicate scheduling for an unchanged observation, unregistered
or closed windows and normal termination. Rerun session interleaving,
blocked recovery, launch, selection and restore controls. Repeat the
ordinary file sequence including the preserved-state restart. Stop
on stale source, lost history, failed restoration or interference with
explicit publication. Keep the exact signed-app checks separate.

## Late selection and composition

A user can move from a selection to a caret and begin composing
while a publication is waiting for recovery. At publication, use the
most recent committed primary range belonging to the captured
document. Never read the provisional caret, retain an old selection
just because it still fits, or derive a reading hint from marked
text. A second publication during the same composition must agree.
Retain the existing validation of tab, lifetime, text and generation.
A cursor move alone must not trigger a new write.

Extend the mounted reading handoff test. Keep the original clean
file case. In a dirty file, start from an in-bounds selection. Move
to the end immediately before composing inside the held writer.
Before attempting a second publication, inspect the saved range,
epoch, recovered source and absence of a reading hint. If the
selection is stale, use the same pre-composition selection as the
initial snapshot when refreshing the range. Skip geometry refresh
until the marked text has ended. No new observer or timer is needed.

## Distinguish stdin recovery from session readback

A user piping a draft into the app must get an answer only after the
app can restore the text. The test first prepares recovery on a
background task, then checks how the app handles an uncertain session
write. Its original five-second poll could expire before the session
test even began. Preserve [the first failure](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8030248521).

The command server allows 40 seconds for acceptance. Its five-second
main-actor handoff and individual socket write limits are separate.
This test calls a fresh receiver directly and includes neither
transport step. It cannot establish total CLI performance.

Use one monotonic deadline from before submission until after the
handler finishes. Keep the five-second limit from recovery completion
to the finished answer, inside the same overall ceiling. Observe
the existing recovery hook before publication, including a still
hidden window and a nonterminal mailbox. For this new request, the
receiver's completion callback follows admission finish. Await that
signal explicitly. Require the terminal event, exactly one write,
no leaked stage, the right visible owner, and all the original
readback and restart checks. Report time in both phases. Leave
production timing, persistence, general wait helpers and the other
tests unchanged.

Use a private test build to hold both recovery flushes without
replacing either. The original wait should fail before any session
write. The new observer must still verify every outcome. Also hold
the publication phase and require failure. This is a controlled
interleaving. It cannot reconstruct the original transaction times.
Repeat the wider tests without a competing build or injected waits.
