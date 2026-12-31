# Find the selected phrase after moving the cursor

## User journey and baseline

In [#6](https://github.com/Joncallim/mostlytext/issues/6), E10 reserves
Command-E for Use Selection for Find and Control-Command-E for Inline Code.
E22 added a per-tab Find field. On current main `0c9bb9d7`, the Edit menu
does not install the standard Find submenu that E10 assumed. Command-F
seeds Find from a selection that still exists when the bar opens.

In installed private build 9, select all six letters of “sample”, press
Command-E, Right, Command-F. Twice the search was empty. The macOS Find
pasteboard also remained empty. Opening Find with the selection intact
found the word once. Saving, changing the document, and reopening the
search bar to type the phrase again should all be unnecessary.

## Route, state and boundaries

Add the missing Edit command to WorkspaceCommands. WindowCoordinator
resolves the key window, active tab, attached editor and first responder
again at invocation. The command is available for the focused source
editor in every format. An empty or invalid primary selection, marked
text, an attached sheet, a detached editor or focus elsewhere leaves
both destinations alone. Check UTF-16 bounds against live storage.
Follow the same primary range as Command-F, even with several selections.

Only an explicit Command-E copies the phrase to the system Find pasteboard.
This board is intentionally shared between Mac applications. Never read
it into the app automatically, write to the general clipboard or record
the phrase in recent searches from this command. The per-tab query gets
the exact text immediately. Do not activate the bar or change selection,
focus, composition, Undo, bytes on disk, other tabs or windows. An already
open search uses its current update path. Preserve Command-F's existing
precedence when there is a new selection. Copy work is synchronous on the
main actor and limited to the selected text. No new task, service, network,
resource authority or setting is involved.

## Checks and stopping conditions

Check selection → Command-E → collapse → Command-F in the real app, with
an old query as a negative control. Use a private pasteboard in mounted
tests. Check rich Unicode, CRLF, multiple selections, native text input,
an empty selection and focus in the Find field. Check the Inline Code
shortcut separately. Keep the existing command and tab tests. Add the
menu label to the current catalogues with review state intact. A leaked
query, unrelated clipboard change, stale target, changed author text or
lost focus stops the repair. Report the signed failure and the separate
development result on #6. Repeat the installed check on a new signed build.

## Search while the bar is already open

Review found that a query change normally reveals the first matching
word. That can steal the editor's selection before the next keystroke,
even when the command itself leaves the cursor alone. Retire the prior
search immediately and distinguish this command from a typed query.
Recompute highlights at the chosen primary offset without a reveal.
Repeat the command even for exactly the same phrase at a new location.
Keep the current domain, invalidate stale answers and let normal typing,
opening and navigation keep their existing behavior. Stop if a late
result moves any selection or changes where the next edit lands.

### Repeated rows inside a retained range

Keep the allowed region separate from the preferred literal match. With
four identical CRLF rows, select the last three as the search region.
Using the final two rows as a phrase should make those two rows current
for Replace. The earlier pair overlaps them. Verify the full phrase is
inside the region in absolute UTF-16 coordinates before resolving that
overlap. A start before the region, an end beyond it, a different phrase
or a rejected whole word leaves the original search order in effect.
Losing the search region must still stop replacement. Keep regex order
and folder search unchanged.
