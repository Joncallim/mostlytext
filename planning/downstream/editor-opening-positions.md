# Where editing starts after opening a file or choosing a row

## Owner summary

A newly opened file should let you type where you are looking. A click
inside a heading or JSON value row should take you to that source. On
the private Mac, the first key went below the last visible page, and
clicking near either edge of a row selected it without navigating.
Set the initial insertion point once, before restoration. Give the
existing row action the space the list presents to the user. Avoid a
late reset, an unexpected jump from an arrow key, or interaction with
another row. Keep session data, file contents and permissions intact.

## Baseline and observations

This is a correction to the existing editor, session and Outline
contracts for [#17](https://github.com/Joncallim/mostlytext/issues/17)
and [#6](https://github.com/Joncallim/mostlytext/issues/6).
Start with main `52c2f2fb70d0162f7d69e0ef330e002ac03c049a`. The signed
control was 1.0.0 (9) from `c7e2e0fc`. Its creation path and both
Outline row actions are still present. Native tabs each own an editor.
Showing a row as selected has never implied activating it with the
keyboard. The assumption that an actionable cell fills the visible
row needs checking separately.

* Open a document containing `# Letter 01`, an empty line, then
  `Row 001 in letter 01.  ` through `Row 316 in letter 01.  `, each
  with two trailing spaces and a line feed. The title and first lines
  are visible. All ten numbered variants (01 to 10) reported a focused
  insertion point at 7,597 UTF-16 units, the end. In the first, typing
  z matched the exact digest of the original bytes followed by z.
  Cancel kept it. Undo restored all the bytes. The separate dirty-title
  problem after Undo belongs to [#500](https://github.com/Joncallim/mostlytext/pull/500).
* In split view the 40-point Markdown row started at y = 325. At x = 65
  the clicks at y = 334 and 359 selected the row without selecting the
  heading. Return or a click at 344 selected 17 units at 196,563.
  Its label was only 19 points high. Repeat for a JSON string value,
  with a 40-point row from y = 485. Clicks at 491 and 518 missed the
  value. Return and 505 selected the same eight units. These are
  observations at one window size, never constants for layout or tests.

## Ownership and failure rules

1. Constructing an `EditorTextSystem` installs its source in an empty
   native text view. That replacement can leave the point at the end.
   Test this before changing the constructor. A new system owns its
   default only until a command or explicit position is applied.
   Choose zero synchronously on the main actor before handing the
   instance to the store. Do not do this on mount, focus, reload, or
   every call to `setText`. Store hits keep their selection. Restored
   cursor, selection and scroll, a file jump and a later user edit all
   have priority. No additional document walk, timer or undo action.
2. In `OutlineRowView` and `JSONOutlineRowView`, let the existing tap
   occupy the row's proposed area. Keep list selection, current heading,
   Return and disclosure distinct. Prefer shared native layout over a
   screen coordinate or a new event monitor. Do not navigate from the
   list's selection setter. Preserve the revision captured by the row,
   source equality checks, marked text protection and page limits.
   A stale row must remain harmless. Do not change the data model,
   regenerate all headings or add a second parser.
3. Ordinary scrolling maps the editor's top visible line into its
   Preview block. Command-Down on a very long paragraph still needs
   a separate check at the document boundary. Do not substitute a
   forced selection, a per-line search, or an estimated height for
   that evidence. Keep explicit heading jumps separate.

There is no new dependency, stored preference, permission, external
input, menu or translation. Use native focus and the existing reading
and accessibility order. No data leaves the app. Rendering and export
of authored bytes stay unchanged.

## Acceptance

First require a first-key failure through a mounted editor and verify
the constructor independently of file I/O. Cover blank and nonempty
content, a non-BMP character, combining marks and mixed line endings.
Check that explicit selections survive reuse. With the existing macOS
test host exercise actual Markdown and JSON rows, including Return and
the two sides of a row. Derive points from current table geometry.
A row-selection change alone is insufficient. Verify the exact source
range and unchanged bytes. Stop and revise the approach if sizing or
input delivery cannot be demonstrated with a mounted control.

Run the relevant app tests and the locked EditorCore, OutlineUI and
Workspace selections with serial native tests on the isolated Mac.
Verify in the ordinary app too. Reopen multiple files, exercise duplicate
opens, Command-1 through Command-9, Control-Tab, Cancel, Undo, the first
edit and the remembered selections in split, editor-only and Preview-only
layouts. Relaunch with one clean file missing. Compare saved offsets,
visible content and disk bytes. Keep first failures and track hosted
checks, the next signed run and release approval separately.

## When a wrap changes just before an offscreen jump

The combined Debug package run on the development Mac exposed a second
assumption. After inserting a long prefix, a request from Preview or
from a multi-selection can need the new layout immediately. The previous
caret at the end had incidentally kept the last paragraph available.
Moving it to the start exposed a real miss. A test of syntax colouring
found it before it could even check the final colour.

Keep `MarkdownViewportPainterTests.editBeforePaintedViewportClearsShiftedOffscreenAttributes`
intact. It was the sole failure in 1,868 tests and also failed alone.
The fixture inserts 800 x characters at offset 3. The new target starts
at 2,991. In three runs the mounted editor stopped at 2,883, both
immediately and after parsing. Removing the painter before the edit
still missed the last span. Moving the caret there after the edit
did not help. Starting it at the end did, as did completing layout
before the reveal. This is separate from the heading jump and is not
evidence of a parser crash.

Keep ownership in the existing synchronous source reveal. Test the
smallest layout operation that resolves the current wrapped paragraphs
before the destination is read. Preserve the large-document relocation
and the existing selection, focus, marked-text, revision and attachment
guards. Check ownership after operations that can cause callbacks. A
newer navigation must always win. Do not force layout of all paragraphs,
introduce a timer, impose extra work on ordinary typing, or change
the cursor to make a scroll work. Verify with a mounted editor without
the painter, with the original painter test, and with both selection
history and Preview in the combined build. Compare the exact source,
selection and visible range against the result of the requested edit.
