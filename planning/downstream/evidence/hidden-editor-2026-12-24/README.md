# Keep a hidden editor ready for the return to Split

## What the user should see

Find in Selection keeps searching the same passage after Preview
Only. Commands that need a visible editor become available again
when it returns. Selecting a heading in Outline while reading
Preview also brings the editor to that section on return. The
risk is targeting the wrong window or applying an old scroll to
different text. Check the active owner and reuse the same source
checks as Preview navigation. This does not add search inside a
rendered page or change the licence viewer's own Find command.

## Why the previous behavior failed

This amends the [reader position design](../redo-recovery-2026-12-24/README.md)
for [#6](https://github.com/Joncallim/mostlytext/issues/6),
[#17](https://github.com/Joncallim/mostlytext/issues/17) and
[#8](https://github.com/Joncallim/mostlytext/issues/8). At main
`411216c0` an editor could outlive the view that presented it.
An independent review of the combined app, tree `6118d663`,
identified two paths where this mattered. Check both in the
mounted app, including the newer reading and Find changes.

The first run at `e320e481b78d5980ef4f5306dee9bdffec6d79ca`
used the [guest test host](../redo-recovery-2026-12-24/README.md#combined-application-checks)
in Debug on macOS 26.6.2. Both functions failed with 15 assertions
in 31.289 seconds.

* `previewOnlyCannotFormatJSONOrClearTheEditorsFindScope` opened a
  valid JSON document and searched for the second occurrence of
  `cat`. Format JSON was enabled after the editor detached even
  though applying the command requires a live editor. Command-F
  deactivated the hidden Find bar, losing the search range (16, 3)
  and its one match. Returning to Split did not recover the search.
* `readingAfterHiddenOutlineJump` used 120 numbered headings with
  carriage return and line feed endings. A click on Section 0080
  reached it in Preview with the correct hidden selection. Setting
  the selection cancelled the previous position. There was no new
  editor request at UTF-16 offset 1520. Returning to Split settled
  at 722 without earlier navigation and 0 after visiting Section
  0020. Both missed the expected rendered heading as well.

Guest archive SHA-256
`a08fa3e16f300b241bc9a2ab313ee25775023067900ea1cd3857f7650838a5c7`.
Log SHA-256
`1ef639952849d7eb0ef386774906042564292b960751e5dc119c043e16f09d6b`.

## Where the checks belong

1. Use the actual key document window in `WindowCoordinator`.
   Resolve the effective tab layout including the settings default.
   Check the mounted editor belongs to that tab and window before
   enabling or handling a command. Keep the licence window route
   in `WorkspaceCommands` and the marked-input checks. Refresh on
   attachment. Avoid work on ordinary typing.
2. `DocumentEditorSplitView` still consumes Outline clicks only
   against the matching parsed source. After setting a hidden
   selection, record its Markdown line through `rememberPreviewLine`
   with the same current frame, tab and exact source checks. Leave
   JSON selection, marked text, visible editor animation and later
   user scrolling with their existing owners. Do not give focus
   to a detached view.
3. All view checks are on the main actor. Revalidate asynchronous
   JSON formatting before applying it. Never keep a detached view
   alive to perform a command. No new periodic work, document scan,
   parser, network access, disk format, wording or shortcuts.

## Proof required

Repeat both tests in Debug and optimized Release, including the
actual editor offset, selection and rendered Preview on return.
Exercise exact and stale hidden sources, multi-selection, marked
input, command focus and the existing return-to-split cases. Keep
native keyboard access, title and selection semantics. Review the
integrated code before merge. Final installed and localized app
testing still belongs to its candidate.

## Mounted Debug result

Both original cases passed at dc75fbad in the private Mac host.
The selection included the hidden source checks, Outline jumps,
command refresh, scoped Find and JSON formatting. All 20 tests in
six suites passed in 21.586 seconds. Source review checked the
visible command owner and stale position guards separately.
Log SHA-256
`9e3375a566998381b547e4aba9e3f939f94563c30207091d41f8cced4ae9374b`.
