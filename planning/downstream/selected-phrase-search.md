# Keep Find on the phrase the user selected

When a phrase occurs twice with shared letters, an earlier hit can hide
the text the user chose. Find should still locate that phrase inside
the selection. Opening a literal Find from the editor should also let
the user replace the selected occurrence directly. Keep matches in the
original document so word boundaries, line anchors and replacement
coordinates stay accurate. Do not add matches that overlap one another.

## Baseline and journeys

This amends [editor search](../epic-22-implementation.md) sections 6.14,
10g and 10w for [#6](https://github.com/Joncallim/mostlytext/issues/6) and
[the F03 reproduction](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8191697311).
The baseline is [build 9](https://github.com/Joncallim/mostlytext/commit/c7e2e0fc679329d14e3c3d7aeb831d617a87282f).
The [release requirements](../RELEASE_HARDENING.md) still apply.

Select the last two words in `cat cat cat` with In Selection enabled.
Find supplies the right query, then claims there is no result. Repeat
on rows two and three of five identical CRLF rows. Starting with the
option disabled moves the selection to rows three and four before the
user can turn it on. The first pass had already advanced past the
chosen start when it rejected an earlier hit. The whole-word bug in the
old substring implementation still rules out slicing the text.

## Ownership, scope and ordering

- The editor model owns the live selection scope. Keep existing rules
  for a caret, dismissal, lost scope, edits, remounts and replacement.
  Use the existing package boundary to give the single-buffer engine
  a concrete document range. Keep folder search and its caps unchanged.
- For a scope, start literal and regular expression matching at its
  lower UTF-16 bound. Keep original document coordinates and neighbors.
  Require the whole result to fit, including the carriage return added
  by newline normalization. Preserve real word breaks and line anchors,
  lookaround context and the existing greedy match at the far end.
  Clamp a valid start with an overlong upper bound. Reject a start
  past the document even for a zero-width regular expression. A
  rejected whole word does not consume its text. In a selection
  resume at the next possible word start, including inside a rejected
  phrase. Only accepted matches reserve a non-overlapping interval.
- For an explicit literal Find opened on selected text in the whole
  document, prefer the chosen hit when it is eligible. A prior hit that
  straddles the chosen start yields to it. Keep earlier disjoint results
  and continue in order after the chosen phrase. In ambiguous repeated
  text this can change the non-overlapping count. Replace All and
  Select All must operate on the same displayed list. No preferred
  hit for arbitrary regular expressions, empty selections, navigation
  or an ineligible whole word. An input change or dismissal must not
  carry a preference to a new document. Repainting unchanged results
  cannot silently retarget a replacement.
- Keep the existing detached matcher, input checks, cancellation,
  generation ownership and two-second regular expression deadline.
  No second document scan or document copies. Verify the selected
  occurrence at most once against the source. Full-document literal
  search without an explicit selection and folder search keep their
  existing ordering. No new parser, storage, permission, network,
  file-format, translation or export behavior.

## Implementation and proof

First capture failing model and mounted Find cases. Then adjust
`EditorFindModel`, the existing `TextSearchEngine` and adjacent scope
documentation. Compare exact selected offsets, count, navigation,
replacement and bytes, including whole words, adjacent repeated text,
lookarounds, line anchors, mixed terminators and supplementary scalars.
Retain the original timeout, stale-work and non-overlap tests. Check the
unchanged callers with focused package and mounted app runs, then the
selected hosted checks. Keep failed controls and any installed repeat
separate. Reverting these edits restores the earlier matching policy and
requires no data migration. Check the exact final signed application
before declaring the release path complete.
