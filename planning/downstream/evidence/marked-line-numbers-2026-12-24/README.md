# Keep line numbers aligned while composing text

## Owner summary

An accent in progress on line one can make the blank line below it
say 3. TextKit, the system that draws the text, already shows the
provisional character. The line numbers still use positions from the
saved editor model. Keep that model stable and let the ruler and its
current-line background read the provisional positions together.
This change must preserve ordinary typing, selection, undo, recovery,
scroll position and the cost of showing a small part of a large file.
It changes no action, wording, file format or input method.

## Evidence and ownership

[Observed twice on 4137b5fd](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8027676161)
in the split editor with Outline visible. On the first line of the
1 MiB release fixture, press Option-E after the heading marker and
hold the accent. The blank second line receives the third number.
The next paragraph has none. This also happens after the document
settles. Committing the accent and saving wrote the expected bytes.

Work from `05c522e7` in [#491](https://github.com/Joncallim/mostlytext/pull/491)
to include its existing undo and final-row repairs. This is a narrow
correction to [E22 §6.1 and §6.6](../../../epic-22-implementation.md).
Preserve the [test evidence rules](../../../RELEASE_HARDENING.md).
No new package, dependency or storage owner is needed.

## Contract

The document line index maps UTF-16 positions to logical source lines.
AppKit's marked text changes storage without publishing each intermediate
edit. The visible fragments then belong to another coordinate space. A
one-unit insertion moves line two to the old start of line three if
line two is empty. A fragment at the new start of the paragraph fails
the ruler's exact-start check. Suppressing drawing or making wrapped
fragments into lines would leave the positions wrong.

* Keep the existing index for committed commands, publication and
  history. Limit a transient projection to the text system that owns
  the mark. Use actual storage positions, including a replaced selection
  and subsequent changes in length. Invalidate a previous projection on
  document replacement. Do not retain a string or layout fragment.
* Reuse the unchanged prefix and suffix. Count only the affected line
  boundaries, inspecting the neighbours so joining or splitting CRLF
  is correct. Use the same LF, CRLF and CR rules as the document.
  Neither the covered selection's old bytes nor all following line
  starts need to be copied. An unusual disjoint update must include
  all changed positions. No guessed offset may index live storage.
* Use the presented lines for label positions, digit width, the active
  line, the current-line background and the final empty visual row.
  Keep the real first-row baselines and visible-only layout. Use the
  live selection during a mark and the original primary selection rule
  outside it. Repaint on changes to marked input even when the caret
  stays put. Do not publish intermediate text to trigger a repaint.
* On completion or cancellation use the ordinary document path. Guard
  a replacement during an input callback. The existing AppKit undo
  grouping, model synchronization and committed reload rules remain
  authoritative. A different tab cannot inherit the mark.

## Evidence required

First compare actual drawn numbers with and without the one-unit
accent in a mounted editor on the unmodified product. Preserve the
failure. Compare incremental positions against a freshly indexed live
string, including line endings, equal-length replacements, emoji,
multiline changes, final empty rows, explicit replacements, ending
input and storage replacement. Check that marked input does not
publish a document edit. Verify the existing draw, composition,
current-line, selection, undo and large-document suites. Repeat the
original sequence in the ordinary isolated app. Keep performance
measurements separate from visible colour timing and final
signed-application acceptance.
