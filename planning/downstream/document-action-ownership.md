# Document actions that cross a suspension

[Issue 17](https://github.com/Joncallim/mostlytext/issues/17) covers folder
and document identity (F18, F19 and F21). [Issue 8](https://github.com/Joncallim/mostlytext/issues/8)
also requires E14 command targeting. This amendment to the E14 and E22
implementation plans starts from main `8c8548a3594fddc9fb997e16395c2f745c73c471`.
The remaining risk is between choosing an action and using its input or result.

- Capture the selected document window, tab, editor, revision and selection
  synchronously. Menu and palette actions use the same admission test. Check
  ownership again before a filter can read or send text, including after a
  change of focus. No marked text, detached editor or retired owner may start a
  filter. Keep per-tab cancellation, one undo step and result checks on return.
- Preserve the bookmark's object and its lexical alias for Open Recent. Check
  the selected identity when entering the existing document queue, after load
  and before focus, presentation and recent-list publication. Reject a loaded
  revision belonging to another file even if the path has changed back.
- A delayed workspace action belongs to its controller, root request and
  physical directory. Reuse existing checks at row activation, open admission
  and delayed reveal. Carry the selected row through to the destination. No
  ambient-window fallback when the origin disappears.
- Outline interaction must bind to the completed source even for canonically
  equivalent spelling with the same UTF-16 length. Never normalize editor text.

Use the existing coordinator and model owners, with no new access grant,
persistent fields, dependencies or UI strings. Exercise real file replacement,
continuation boundaries, a real marked range and a local command with an
observable launch. Keep the normal alias, selection, undo, navigation and
two-window cases as positive controls. Run the integrated tests on isolated
macOS. The signed GUI matrix remains a separate check.
