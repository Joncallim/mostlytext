# French resource review drafts — 29 November 2026

## Owner summary

The installed French settings check found English app copy. Earlier batches
filled missing keys and selected package resources; this batch replaces the
remaining English review drafts in app and package catalogs where the text is
ordinary user-facing language. It changes no Swift behavior, source-English
keys, other languages, or localization ownership. Translator comments that
still called French an English draft are corrected. The values remain marked
`needs_review` until a French-speaking reviewer and the protected native UI
check can assess wording, layout, VoiceOver, and first-run behavior.

## Source and decisions

The clean baseline is `85a069c49c309d7c510f93cc3818e32826a91447`.
`MacDown2/MacDown2/Localizable.xcstrings` retains 500 keys. This pass changes
278 French string values across editing, navigation, settings, external-file
recovery, export, and error surfaces. Eleven package catalogs gain 27 more
French draft values for contributed navigation, diagrams, file errors, JSON,
math, filters, search, and workspace state. This pass preserves interpolation
arguments, Apple inflection markup, code tokens, filenames, and the existing reviewed
French plural substitutions. Stable names and technical labels such as
MostlyText, Markdown, HTML, PDF, UTF-8, UTF-16, CRLF, and `OK` remain literal;
several ordinary French words (`Format`, `Source`, `Style`, `Version`) also
correctly match their English spelling. An isolated `W` label is left pending
contextual/native review rather than guessed.

The deterministic 15-catalog inventory is regenerated for 277 corrected
translator comments; its keys, locale states, and placeholder signatures are
unchanged. No English, Japanese, or Polish compiled resources change. The
French compiled resources change at exactly 305 keys, with no keys added or
removed. Structural checks validate placeholder signatures but do not judge
translation quality.

## Verification and remaining acceptance

Run the catalog inventory and Transifex structure checks, localization tests,
compiled-resource comparison, strict format/lint, ordinary compliance, and
the selected hosted checks on the exact final head. The protected desktop
must inspect the installed French settings/sidebar, first run, recovery and
export surfaces before any #3 language/layout checkbox is considered. A
French-speaking review and pseudo-localization remain required. The final
post-stabilization string freeze is separate; this draft does not close #3.
