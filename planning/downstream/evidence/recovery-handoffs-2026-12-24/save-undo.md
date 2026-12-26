# Give Undo a stop at the version written to disk

A writer who deletes a letter, saves the file and types at that
position should get back to the saved text with one Undo. A second
Undo should still undo the deletion. Changing the file name, using
a different encoding or waiting for a slow disk must not put the
saved version out of reach. The risk is breaking someone else's
typing group, ending composition, or discarding earlier history.

## What failed

[The first keyboard observation](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8088173465)
used the ordinary Release app from `73bc15ad`. In a 1 MiB document,
deleting the a at offset 3, saving and then typing c made the next
Undo reinsert a. The saved file did not contain either letter.
The recovery draft matched the old text with a selected. The
original accent sequence had the same result. The isolated accent
sequence in a new process worked. This extends the [draft and Save
As design](README.md) and the [line history checks](../document-save-2026-12-23/mixed-selections.md).

## Ownership and failure handling

AppKit can treat a deletion and a later insertion as one replacement
even across event groups. The proposed test holds those events apart
and uses the real editor, binding, file writer and undo manager.

* Workspace identifies the tab that owns the snapshot by document,
  recovery epoch and path. The window maps that tab to its existing
  editor. A save cannot create or focus a view. Another window or
  the newly active tab must never supply the target.
* Separate typing when the snapshot is accepted, before waiting for
  disk work. Save As can suspend even to check the chosen location.
  A completion callback would be too late for the first later edit.
  An attempt that eventually fails may separate two typing gestures
  but must never register an empty operation or drop history.
* Keep the editor's existing undo manager. Do not insert text, change
  selection, commit marked input or group operations across a wait.
  No changes to destination authorization, file writing, session
  format, conflict resolution or recovery retirement.

## Test boundary

Start with two separate input events and an explicit Save between
them. Compare text, selection and disk bytes through both Undo steps
and Redo. Exercise Save As, in-place Save, editing during a write
and a no-save control. Check the original ordinary keyboard sequence
including the cancelled accent. Preserve first results separately.

## Reproducing the keyboard failure

At `aa51ee93`, inserting text and closing undo groups by hand
passed in 1.379 seconds. That approach obscured the problem.
At `493e2bad` the test sent key-down events to the window and
waited for the real undo event group to close. The editor was still
combining the deletion with the next insertion. Without a save,
combining them was expected. With either kind of save, Undo still
returned a selected a at offset 3 with no earlier step left.
Eight checks failed in 3.390 seconds.

The regression on `48c47e88` uses `## aHeading\r\n`. It deletes
a and types c either while the write is held just before publication
or after the write has completed. It runs both orders for Save and
Save As. The latter supplies the chosen destination directly. All
four cases reproduced the wrong Undo state. There were 16 failed
checks in 3.389 seconds. The failure was in editing history. The file
writer did save the intended bytes.

## Save and Save As now end the typing group

The workspace reports the identity of an admitted save through
`onSaveSnapshot`. The window looks up the existing text view for
that tab and calls `breakUndoCoalescing()` when there is no marked
text. This runs before the first suspension of the save attempt.
There is no matching break at completion that might split a later
gesture. The completion still checks the original document and
recovery epoch. A tab switch cannot redirect the callback.

The same regression passed in the three-test Debug selection at
`601da18d` in 3.878 seconds. The other cases exercised composition
and a second close. A separate source review checked admission,
marked text, inactive tabs, retry and history ownership. Its suggested
extra check at `6155e746` records both snapshot callbacks during
a metadata retry after switching tabs.

| Local mounted run | SHA-256 |
|---|---|
| Artificial undo groups | `7c76ec69f9cd521c0440229fff57f96bbae17b06f76621664b6c710418a2a4d4` |
| With and without saving | `216915b0a569bb62d99d5a5a9a534fbba891ae32ef95df5cd0edcaa9f9bd9000` |
| Both write timings and destinations, before | `61df2e9c76f39e97eb47a77d899a5c05e64c708653ab64dc3b591e84b273f2bb` |
| Three tests including the same four cases, after | `56d5761a5298e11d229842dc59d235039b6505bca50800fb8ff6872a0684113a` |

## Installed keyboard check

The [pass after the repair](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8088723236)
used an ordinary local Release build in an isolated macOS 26.6.2
guest. See the [combined record](verification.md) for build details.

1. Open the 1,048,576-byte fixture in Split with wrapping off.
   At offset 3, type a, save, quit and reopen. The insertion was
   at offset 4. Typing b produced `## abSection 00000`. Undo and
   Save left a. Deleting a and saving restored the original bytes.
2. Type a, start an accent with Option-E and cancel it with
   Backspace. The two input dispatches were 41.614 ms apart. That
   interval says nothing about paint latency. Undo and Save now
   returned to the original file. The next Undo restored a selected
   at offset 3, length 1. Redo twice restored the deletion and the
   later insertion in that order.
3. Delete and save again. Type c. Undo, Redo and Undo restored the
   correct recovery draft and cursor each time without changing
   the on-disk file identity or modification time.
4. In a separate control, press Command-S while the accent is still
   pending. Both TextEdit and MostlyText finished the accent, left
   the editor marked as edited and still had the original eight
   bytes at the immediate check. TextEdit autosaved later. A second
   explicit Save produced identical 11-byte files, the UTF-8 bytes
   of `a´Heading` and a line feed. This covers one input method
   and one key sequence.

The large file matched SHA-256
`ab324bbbd9e042518abac16949cd8258ef3b6ca3b33c1fc2aeea057935216173`
after the final quit. The 40-record manifest SHA-256 is
`589366e22e361d9d01e1eb5b37b54d2fb1e79eea82d9cbc343343e9f40447449`.
The earlier failing keyboard records have a separate manifest,
`ff27c2b17086be2700e39f28d32e99679e6f2626a8f9eb7117c0ceb0af28659c`.

## Checking the saved version in the full app suite

The [first hosted app run](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8104832201)
on `34394752` ran 1,105 tests in 185 suites. All four cases of
`undoCanReturnToTheSavedDeletion` stopped before the first Undo.
The manager still had one group open. The log did not distinguish
the two keys or identify the runner's event mode.

### Why the test stopped

The test sent each key to the window and waited for AppKit to
finish the event. A task can resume without returning to the outer
event loop. In a disposable macOS 26.6.2 guest the original test
passed all four cases. For a controlled comparison I recorded group
notifications and kept the test running in a second run-loop mode
while it waited for each key to finish. All four cases then stopped
after Backspace, with one opening and no closure. The 100 waits
of 10 ms each could finish in that state.

The normal trace showed AppKit finishing the group in the outer
application event handler. Running a nested Foundation loop worked
in a standalone experiment but failed in the foreground app, even
in the default mode. Looking for another event, delivering the key
through the application and refreshing the windows also left a
group open. This reproduces the faulty assumption. It does not
establish the exact schedule on the hosted machine.

### Keeping the test sensitive to a lost Undo step

Two other controls explain the [test change](https://github.com/Joncallim/mostlytext/commit/90b369583934e533c886562089c0f78d628b8adb).

* Starting a group for **both** keys forced them apart. All four
  cases then passed even with the save repair removed.
* Ending an automatic group ourselves reproduced the history errors
  on the broken copy, but the repaired copy raised an exception
  when the next key tried to register Undo. I stopped that trial
  and retained its exception and sample.

The test now owns only the Backspace group. It restores automatic
grouping before starting Save and requires that the deletion can
still combine with typing. Immediately before the next letter the
editor must have ended that sequence. AppKit handles the new key.
[Undo](https://developer.apple.com/documentation/foundation/undomanager/undo%28%29)
can finish one open event group before replay. The test rejects
nested groups, checks for the same manager and requires zero open
groups after Undo. It still checks the text, binding, selection,
disk bytes, two Undo steps and both Redo steps.

With this arrangement, the recorded trials in the normal and
delayed modes each passed all four cases. In each mode removing
only `view.breakUndoCoalescing()` caused 16 history failures.
The second letter combined with the deletion. Undo selected the
original a and no earlier Undo step remained.

### Verification without the event recorder

The guest used the test and product code from `90b36958` using
the [foreground test arrangement](verification.md). The negative
copy changed only the call above. Each run used a fresh process,
serial Swift Testing and the committed package versions. The
Debug negative took 7.367 s. Each of the four combinations failed
all four history checks and the new check before typing. With the
call restored the focused Debug run passed in 3.489 s.
The focused Release run passed in 3.033 s.

| Selection | Debug | Release |
|---|---:|---:|
| Session restoration, including all four save cases | 43 in 213.177 s | 43 in 157.969 s within the combined run |
| Composition and line moves with automatic grouping controls | 14 in 2.636 s | 14 in 2.446 s |
| Launch, recovery, document ownership, Finder moves and restoration | — | 159 in 15 suites, 311.429 s |

The combined run had no skips. The groups overlap. These are
foreground engineering checks, using a separate entry point for
Swift Testing. They do not establish spontaneous closure of the
first Backspace in the app test host or acceptance of a signed
installer. The earlier ordinary keyboard result stands on its
tested build. An independent reviewer checked the test change,
group balance, real keyboard delivery and the recorded comparison.
No production code changed in this step.

| Local evidence | SHA-256 |
|---|---|
| First hosted log | `23d267ac84c15aa538e2d4883c399f65423b12edb79076d8555b5b7184889693` |
| Comparison of guest inputs | `e5c05c5b17c0347f412f7713cfa50a789d2ced33d0841b834e3763cabb1e362e` |
| Debug without the save break | `d80e7aa42a197c92340e8f587655aa66c6be1f15ca7fa5bc449650b617631ab1` |
| Guest results including rejected controls | `4f3213eff5c7e5a6dfb2a420775bfb459253fa07cb9847ba099a5e6ebcdf3415` |
