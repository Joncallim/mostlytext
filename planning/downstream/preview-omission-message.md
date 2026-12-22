# Show the oversized-character warning in the Preview language

## Owner summary

In French the app inserted an English explanation in the middle of a
document. A writer can also type those exact words. Only translate the
warning that Preview creates when a single character is too large to
lay out safely. Keep every authored byte, including the hidden character
and any text which happens to look like a warning.

## Scope and starting point

Issue #3 owns this correction, with #8 tracking the final language pass.
Main `8c8548a3594fddc9fb997e16395c2f745c73c471` has the language
resolver and the exact source splitter, but Preview has no catalog.
Compiler extraction cannot see the English string passed to the
splitter. The 61-site check also misses the computed text path.
The [language selection contract](view-language-bundle-selection-2026-11-26.md)
and [release language sequence](../RELEASE_HARDENING.md#7-e16-string-freeze)
still apply. This change precedes the final freeze.

## Reproduction and contract

In the isolated macOS 26.6.2 guest, private build 7 showed French
menus and an English generated marker between ALPHA and BETA.
A second English marker followed AUTHORED, as it should.
The fenced block contains an x and 17,000 combining grapheme joiners,
then the authored sentence and 2,200 lines of padding. It exercises
the production oversize path without a parser or layout limit change.

* Fixture SHA-256 `dcb23a03d22bddfa5c5646dd3a61a52717299d48090ee28b5f54eede9d6b936b`
  (71,491 bytes before and after opening).
* First window capture SHA-256
  `b68c560a10bd5a7f6b44a5812954ac22e552694169d01c0af5e4f6267ad964d3`.

## Ownership, limits and failure behavior

* Preview owns both warning and display chunks. Use the existing
  FileCore language resolver with a Preview package catalog, the view
  locale and the English source key as fallback. No new dependency,
  lookup service, preferences or release feed. Update local translation
  configuration and inventory. No remote translation upload.
* Only the branch already handling an indivisible overlong character
  looks up the warning. Do not search the document for marker text.
  Keep exact source chunking, CRLF handling, blank lines, the 64 KiB
  parser ceiling and the 16,384 UTF-16-unit display limit. Test smaller
  limits too. Keep each shipped translation within that constraint.
* Derive the displayed text from the source and current language. Avoid a
  second, mutable copy with an independent update lifetime. No new async
  work. Expose the explanation as ordinary readable text. Selection,
  scrolling, clipboard input, source actions, export, undo, filesystem
  access and rendering permissions keep their existing owners.

## Verification and handoff

Use the real compiled catalog for English, regional French, Japanese and
Polish. Combine a long grapheme with authored marker text, decomposed
text and line endings. Confirm source fidelity and marker bounds. Check
both catalogs and compiled key routing, then inspect the actual app in
a disposable guest, including a language expansion control. Compare file
hashes. The broader Preview changes in #486 need a combined build check.
A release-boundary change or lost source is a stop condition. Keep final
language review, VoiceOver, acceptance on the exact signed build and
the release authorization on their owning issues.
