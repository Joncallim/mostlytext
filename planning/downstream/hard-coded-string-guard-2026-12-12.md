# Hard-coded user-facing string guard — 12 December 2026

This is a source check for the #3 criterion "String audit finds no unintended
hard-coded user-facing UI strings". It does not close that criterion: native
non-English launches, translation review, pseudo-localisation layout on the
final UI and the string freeze remain open.

## What the guard checks

`tools/hard_coded_string_guard.py` scans 823 production Swift inputs: the app,
CLI, Quick Look extension and worker, and the MacDownKit and MathSyntax
package sources, excluding resources. The tree-sitter grammar wrappers hold no
interface copy and are not scanned. It fails on any
match that is not listed with a reason in `tools/hard-coded-string-exceptions.json`:

1. A literal with words assigned to an AppKit-style UI property on **any**
   receiver, or passed to an NSMenuItem, NSMenu, NSButton or NSTextField
   constructor, `addButton(withTitle:)` or a `setAccessibility…` setter,
   without `String(localized:)`. The existing selected-sink ledger only covers
   `window`, `panel` and `alert` receivers and a fixed list of sites.
2. `Text(verbatim:)` with a literal containing words.
3. A SwiftUI view or modifier in package sources given a literal key with no
   `bundle:` argument. That key would be looked up in the app's main bundle,
   not in the package catalog that owns it.
4. `NSLocalizedDescriptionKey` and the failure-reason and recovery-suggestion
   keys given a bare literal.
5. A `LocalizedError` description, failure reason, recovery suggestion or help
   anchor whose body returns a bare literal, directly, after `return`, or from
   a `switch` case or `if` branch.

Comments and text inside strings never match. Literals may be raw, multi-line
or wrapped onto the line after their call, and an AppKit assignment is also
checked for a ternary of literals. It is a pattern check, not a Swift parser.

The guard has no source hashes, so ordinary edits don't need a re-audit. A
symbol, number or interpolation-only literal is not copy. CI runs the guard and
its negative controls in the Compliance workflow, next to the selected-sink
ledger.

## Result on main `ef171edf`

- Rules 1, 3, 4 and 5: no matches.
- Rule 2: two matches.
  - `LegacyImportStartupView` showed the original MacDown editor font as
    `Menlo-Regular, 13.0 pt` through `Text(verbatim:)`. The point unit is
    translated elsewhere (Polish `pkt`), and the size wasn't formatted for the
    locale. It now uses the catalog key `%@, %g pt`, with French, Japanese and
    Polish `needs_review` drafts.
  - The theme preview's `` `code` `` sample is Markdown syntax shown in the
    code colour. It is listed as a reviewed exception.

## What was reviewed by hand

A wider one-off pass listed 139 places where a SwiftUI view, modifier or
AppKit setter receives a computed value rather than a literal. Each one was
read at its source:

- Most come from a `String(localized:)` or `LocalizedStringKey` helper, such as
  the folder search counts, status bar labels, error presentations and theme
  picker names.
- The rest are the author's or user's own content (file and folder names,
  heading titles, snippet and command names, recent searches, diagram source),
  standard names (text encodings, syntax modes, font families) or model
  initialisers that the pattern matched by name only.

None of them was hard-coded interface copy. A value computed elsewhere is
outside the guard; the compiled-string coverage check and the native locale
replays remain the evidence for those routes.
