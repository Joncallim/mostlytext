# French settings and sidebar follow-up

## Source and observed failure

The protected UID 502 check on installed ad hoc Release source `261007dfa` found a mixed French/English General settings screen and English sidebar labels. The [native receipt on #3](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-7222934937) records the screen, screenshots and exact stage. Source inspection found these keys already in the app's `Localizable.xcstrings`; their French `needs_review` values were still the English source. No SwiftUI lookup or resource-owner change is needed for this batch.

## Draft values

This change gives French values to 16 app catalog keys covering the observed Folder/Outline/Search sidebar, its open/search actions, toggle and move controls, the General/Editor/Preview & Export settings tabs, launch picker/accessibility label, and Folder Browser toggles. The terms follow existing catalog usage: *dossier*, *plan*, *recherche*, *éditeur* and *aperçu*. All changed entries remain `needs_review` so they are not represented as native-speaker-approved translations. Existing `translated` values and other locales are untouched.

## Checks and limits

The localization inventory unit suite passes 23 tests; the structural and Transifex mapping check reports 15 catalogs, 747 entries and zero errors. `xcstringstool` compiles the app catalog for French, and its `fr.lproj/Localizable.strings` contains the changed values. Diff and JSON parsing checks pass. This is source/resource evidence, not an installed UI result.

Protected native follow-up should inspect the General screen and sidebar under French on the new source, check clipping/VoiceOver labels and leave the test account's language override removed afterward. Native-speaker review, all other app screens, pseudo-localization, final string freeze and the exact signed candidate remain #3 acceptance gates.
