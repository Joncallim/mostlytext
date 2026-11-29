# French first-run and migration catalog coverage

## Owner summary

The French app still falls back to English for the first-run action buttons and
for migration, permission and export messages. This batch adds draft French
catalog values for those existing screens. It changes no migration decision,
file operation or document text. A French-language reviewer and an installed
app layout/accessibility pass are still required before release acceptance.

## Baseline and scope

The implementation baseline is `af21bf024dc94461f56024e82c594c205b03f81a`.
The app catalog has 500 keys. Fifty have no French localization, including the
first-run migration and legacy preference screens; two first-run action keys
still display their English source value. Earlier PR #359 repaired 16 observed
sidebar and General Settings French fallbacks. This batch uses the same
app-owned `Localizable.xcstrings` resource and leaves the other language
catalogs, keys, source English and status of existing translations intact.

## Behaviour and ownership

A French user can start writing, open a sample, review a preserved installation,
choose whether to import old preferences, and understand a blocked migration
without English fallback for these keys. The app's existing SwiftUI/AppKit
localization calls remain the only consumers. No new interface, task, permission
or persistence state is introduced. `%@`, `[TOC]`, brand names and technical
product names retain their roles; the French values are `needs_review` drafts.
The first-run route must keep the same actions even when copy grows; a narrow
screen may need native layout changes after the protected checkpoint resumes.

## Verification and stop condition

The changed catalog must parse and pass structural, placeholder, extraction
and Transifex mapping checks. Compile the French app resource and check the
repaired keys through its actual `.lproj`; source-only JSON presence is too
weak. Check the unchanged English values and all other locales. Run the
repository's affected localization tests and final-head CI. Preserve any
first failure. Do not check off #3's full non-English, pseudo-localization or
final freeze rows until installed UI and language review prove them.

## Local source result

All 50 previously absent French values and the two English first-run button
values now have `needs_review` French drafts. The generated 15-catalog
inventory was refreshed. Structural and local Transifex-mapping checks report
747 entries and no errors; 28 localization/sink-audit unit tests pass. Xcode's
catalog compiler emits `fr.lproj/Localizable.strings`, and readback returns
`Continuer sans importer`, `Migration vers MostlyText` and `Commencer à écrire`
for their exact source keys. A JSON comparison verifies that only these 52
French entries changed; source English and all other locales are identical.
This is compiled-resource evidence, not a native screen or language-quality
verdict. The broader app catalog still contains other English review drafts.
