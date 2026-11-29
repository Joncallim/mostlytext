# French editor, export, CLI and Finder resource coverage

## Owner summary

The French app still shows English review drafts in editor actions, export
recovery messages and Finder document types; the CLI has no French help copy.
This batch supplies French draft values through the existing resource bundles.
It changes no editing, export, command or file behaviour. A French-language
reviewer and installed UI/Finder acceptance remain required.

## Baseline and implementation

Baseline main is `de8885f7f34904c07dae5e01deb6b1fceb283cc5`. The app-owned
catalog work in PR #360 is merged. This slice changes 36 editor values, 62
export values and 15 command-line values that were English or absent in French.
The editor's `Image` spelling is the same in French and English, so it remains
unchanged. The nine Finder type descriptions in French `InfoPlist.strings` also
receive draft French values.
The existing package bundles and stable English keys remain the owners; no
cross-package lookup, new UI or localization abstraction is introduced.

Editor actions continue to carry their existing undo and insertion semantics.
Export text must preserve every `%@`, `%d`, `%lld` and `%llu` argument and must
not weaken any refusal or recovery choice. CLI syntax, `--`/`-` literals and
limits remain exact. Finder source keys and registered types remain unchanged.
All catalog translations are `needs_review` drafts; `InfoPlist.strings` has no
review-state field, so its header explicitly retains the draft status. Translator
comments on the changed package catalogs describe unreviewed values without
incorrectly claiming that every non-English value is English copy.

## Verification and remaining gates

Compare the baseline and candidate JSON to prove only French values changed.
Run the localization inventory, Transifex mapping, compiled catalog readback
for each package, and the relevant repository tests. Verify the Finder strings
file with `plutil`; the normal locked Release build must package it. Run
ordinary compliance and required exact-head CI before merge. Source presence
and compiled lookup do not establish translation quality, installed Finder
language, layout, VoiceOver or the final #3 string freeze.
