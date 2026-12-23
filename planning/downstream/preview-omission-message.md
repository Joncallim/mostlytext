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

## Additional finding from the combined language check

Local integration `7f4c0cfa` renders the marker correctly in the four
languages. Under doubled English strings, the 580-point Settings
window hid Preview & Export and Formats behind the toolbar chevron.
Both menu clicks left Markdown selected. The two captures share SHA-256
`48e02998a4e537722266c0cae34124cfc488265d0f5daafbb761e517220b1f12`.
Manage Themes also shortened three action labels. Normal catalog tests
alone could not detect these defects.

Keep the native Settings scene and six panes. Measure the localized
titles supplied to the tabs, allowing space for their icons and native
padding. Keep the ordinary minimum width, bound expansion to the visible
display and keep the original form height. Allow the theme buttons to
stack if they cannot fit. Preserve keyboard order, accessibility IDs,
selection, import, confirmation and disabled states. No new preference,
language override or action. Check normal and expanded widths, real
clicks, live theme behavior and persistence.

A separate control ran ordinary Foundation formatting with the compiled
catalogs, outside any view. All four normal languages rendered the two
counts correctly. With the string doubling flag alone, the same probe
exposed raw argument tokens and a broken indentation placeholder.
Keep those captures. Exercise a second expansion using valid format
arguments before drawing conclusions about the app's plural strings.
Do not special-case a diagnostic launch flag in production.

## Verification in an isolated Mac on 22 December 2026

The warning now follows the selected language. All six Settings panes
opened on a 1,024-point wide guest display, including in doubled English
and French. The app kept a theme created using the expanded controls.

### Reproduction

Create a new file in a disposable directory with this exact byte sequence.

```sh
perl -e 'print "# Test 7\n\n~~~text\nALPHA\nx", ("\xcd\x8f" x 17000), "\nBETA\nAUTHORED [Preview omitted one oversized grapheme]\nOMEGA\n", ("Almost invisible\n" x 2200), "~~~\n"' > TooLong.md
```

Open it as Markdown. Check the generated warning before BETA and the
literal English text after AUTHORED independently. Change the launch
language with `-AppleLanguages "(fr)"`, repeating for en, pl and ja.
For the toolbar check add `-NSDoubleLocalizedStrings YES` with en
or fr. After the document renders, open Settings and choose each pane.
Check the selected title and form, including the two rightmost tabs.

### Source and results

The branch product subtree (`MacDown2`) is
`6aaa553e086167332452da482b2f4220eda2e7d1`. The initial French probe
preserved the bytes but failed the language assertion. The focused Swift
package with byte-checked copies of the splitter, language resolver,
resources and tests then passed all 11 cases. The local language and
release tools passed 75 tests, including the inventory and catalog
checks. The generated inventory matched. Both compliance modes passed.
SwiftLint 0.65.1 and SwiftFormat 0.63.1 reported no violations on the
1,693 checked files.

For the guest check we also included the pending editing, Preview,
Quick Look, update and file handling changes from #480, #481 and
#483–486. The local integration tree was
`5e7e0c436e58af6cb133db85205f68174365a0f1`, product subtree
`3a98e79ee41e08e27dbd15c5a7de0825613dc1e8`. The locked Release
app and command-line tool built with signing off. Compiled language
coverage found 830 sources, 16 catalogs, 745 distinct keys and zero
missing routes. Both compliance checks and the 75 tooling tests passed
on that integration too.

* The first local test host build omitted a test support dependency,
  `SessionViewStateRoundTripTests`. It failed during compilation.
  Including that file in the isolated selection gave 104 passing tests
  across nine suites on the foreground macOS 26.6.2 arm64 guest in
  9.114 seconds. This includes the four width cases. The test host
  and the ordinary Release app were separate.
* The first Japanese capture on the earlier integration was still
  loading. The settled render and the later four-language repeat
  showed the correct generated text, with the authored sentence
  untouched. The file still matched the starting hash after quitting.
* An early Settings shortcut during launch left the editor in front.
  Only the later 24 selections with a visible Settings window count.
  Each selected the requested pane in doubled English and French and
  ordinary Japanese and Polish. This tests the full window on one
  display. The narrowest unit case checks the width calculation only.
* For a second control we expanded only the compiled English resources
  in a throwaway copy. We retained the numbered plural selectors and
  added “in this document” to both forms. With enough room the app
  showed 37,491 characters and 4,413 words with the added phrases.
  A narrow split exposed only part of the scrollable status. The long
  synthetic folder search prompt still shortened in the sidebar.
* The same control expanded the four theme buttons to “Import a new
  theme…”, “Duplicate the chosen theme”, “Export this theme…” and
  “Delete the chosen theme…”. They stacked without truncation.
  Duplicate selected GitHub Light Copy, made the custom actions available
  and created one theme file. The unmodified Japanese build picked it
  up on relaunch. The file matched through the remaining launches.

### Evidence limits

A second reviewer found no high or medium severity regression in the
changed warning, sizing or theme paths. We still need the broader
language and accessibility pass, including first run and review of
narrow layouts. Repeat on the exact signed candidate. The expanded
resource copy is solely a layout control.

[SHA-256 list for the 48 local captures](evidence/preview-language-2026-12-22/screens.sha256)
includes first attempts separately. The prefixes in the list identify
the baseline (seven), the first combined build (combined, word), the
initial focus attempt (tabs-wider), the settled selections (tabs-settled,
tabs-ja147, tabs-pl147), the second Release run (pristine) and the
synthetic expansion (visible-control). Screen images stay local.

| Item | SHA-256 |
|---|---|
| Combined Release app archive | `ab689ae88e990cd0ba0c7785452688b2cc8f3f88101a73584699b307b134a625` |
| Combined Release app executable | `a605953b167a24c2509ea224e74efd88cdf0cae708248dc1e82a8fbd7019c33b` |
| English expansion archive | `7f09cacfce13f838f740e932ca8f003ff4f37c99c2ad5d9ca61577494e398d8b` |
| Test host result | `70401ce49db750c8aff88a36ed1e1d71d99683f555d0c6419cb26b5f0ae96eb2` |
| Theme after duplicate and relaunches | `985b318621ec6ee744b78ae188d57f38c734d7dc597bc5b49035e2f2d25fdad3` |

## Generated diagram errors and language review on 23 December

During review we found a second way English could enter Preview. A
valid diagram can fail a palette or generated image check after the
user has finished writing it. Classifying that result as a syntax
diagnostic risks showing internal English and blaming the document.
Both the diagram view and the export contribution already have a
translated “renderer unavailable” route.

Keep the current JavaScript, renderer payloads, limits, cache and
resource policy. The Swift adapters handle exact messages from their
own helpers. They keep genuine engine diagnostics intact, including
diagnostics quoting a helper phrase. They continue to handle output
byte counts before classifying message text. D2 already carries the
phase of failure. No new interface string or remote service is needed.

### Before and after

In an isolated foreground Debug test host, the two package suites
covered five distinct helper messages per renderer plus the existing
controls for syntax, dimensions, missing messages and engine aborts.
An extra WebKit control called each bundled page with a valid diagram
and an unsupported palette, then rendered the same input on the same
page with the supported neutral palette. The host used the same test
files, control and locked dependency versions both times.

| Check | Before | After |
|---|---|---|
| Ten renderer and message combinations | Ten raw syntax errors | Ten localized error routes |
| Syntax detail containing the same words | Preserved | Preserved |
| Two real palette refusals | Both misclassified | Both recognized |
| Valid renders after the refusals | Both succeeded | Both succeeded |

The first completed run recorded 12 failures. The second passed all
six test functions in three suites. The remaining eight helper cases
have direct Swift classifier coverage. We did not force those failures
in WebKit. Earlier disposable host assembly attempts stopped at a
working-directory guard, a stale copied test tree and a nested test
macro. The resource files remained identical. The first style check
also caught a one-line conditional, corrected before the second build.

| Input or record | Git tree or SHA-256 |
|---|---|
| Branch product before | `9c99bccaeef988d532c25f5c7e54bf70d9e4a24c` |
| Branch product after | `9c97d7e96c9db370fcb4a9c15eae53fb829b635d` |
| WebKit probe | `33a70fc0c6f5cf40e1dbe239ace100e7f58b87e72bf7c974fc25dacd26d649c7` |
| Failure log | `a4cae9271a169b9e4d0307618ede06ccddfc07654d27a0eb516bd1077cd234a0` |
| Passing log | `f7572a4e5b5a1583d3940555813885d2a864daacaee29fe79f7beee97897f67e` |

### What the text review covers

The independent technical review covered the app and first-party
package sources, compiled language tables, computed labels and the
diagram helpers. It checked 892 English-bearing literal call sites.
887 matched compiled resources after normalization, four were internal
commands and one was a literal Markdown example. The nine distinct
import and recovery messages also matched all three translated
catalogs after joining their source fragments. The compiled French,
Japanese and Polish resources in the combined build matched the
source values for 750 ordinary keys and 13 plural entries per language.
The reviewer rechecked the changed classifiers and the before and after
runs. No further blocking string defect was found in that scope.

Keep authored document content, paths, code, identifiers, licence texts
and external diagnostics verbatim. The catalog review does not establish
translation quality. It excludes third-party scaffolding and Sparkle’s
own interface. Full visual, spoken, keyboard, language review and the
signed candidate check stay separate.

The combined product tree after that fix was
`44d0c50457ffd2e54c5a98f7324f0bfa92f488e8`. The same locked ordinary
Release build passed app, CLI, document, updater and compiled text
checks again. Direct lookups of the renderer error in the installed
bundle layout found the translated value for the app, Mermaid and
Graphviz in French, Japanese and Polish. The 745 distinct keys in the
compiler routing check and the 763 entries across all catalogs measure
different things. The latter count includes separate owning tables.
