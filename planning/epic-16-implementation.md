> Implementation notes for [EPIC-16] Localization: String Catalogs + Transifex migration.
> See `planning/epics/EPIC-16-localization.md` for the epic's scope and acceptance criteria.

## Current maintenance entry point — 4 November 2026

Use [the current localization guide](../docs/LOCALIZATION.md), the live
[MostlyText #3](https://github.com/Joncallim/mostlytext/issues/3) criteria and
[the adopted release sequence](RELEASE_SEQUENCE.md). The ten-catalog counts,
extraction/tooling observations and old Transifex walkthrough below describe
the original September implementation. They are not current compiler-key or
translation acceptance. Current owned catalogs include later editor, CLI,
encoding and search resources, with explicit unreviewed language deltas.
Final E16 follows private candidate 1/native verification; no final freeze is
claimed by interim source checks.

### Narrow licence windows and empty outlines

People using Polish should be able to read both the name of the licence
control and the message shown when a document has no headings. On private
build 9 the title had only 13.5 points of width at the minimum window size.
It broke into individual letters and ended in an ellipsis. The 140-point
sidebar shortened the empty state even though there was space below it.

On [main at a150ed99](https://github.com/Joncallim/mostlytext/commit/a150ed992c3e19f8a98eeec0bc3cfa8a60f7a69c)
the two long options still compete with the title on a single row. Keep
one segmented picker. When its title would compress, place the title
above it. Use the actual control sizes to decide. Switching from a
segmented control to a radio group made the title readable but lost
keyboard focus in both directions.

The native Find bar can hold the scroll view at its previous width. In
the first trial 726 points of text had to fit into 446 points. Both
search arrows ended up outside the window. Use the finite size proposed
for the scroll view, keeping the same text, selection, search and
keyboard responder. Let the sidebar's empty message wrap just like its
unsupported format message.

After the control repair a Polish window still hid the selected
Graphviz match during a drag. Its eight characters started at offset
1,389 while the new visible range ended at 756. The selection and
search field both survived. The narrower text had wrapped farther
down the page.

Keep a match in view when it was visible as the drag began. Check the
same native selection when the drag ends. Leave a reader who scrolled
away alone. Never restore a stale selection or move focus. Use the
existing read-only text and Find bar. Avoid copying the document,
laying it out for every mouse movement or scheduling a later scroll.
Exercise both the visible and scrolled-away cases and check the actual
matched text after a resize with the full notices.

If someone scrolls in this window while dragging its edge, respect
their new position. AppKit signals user scrolling separately from
rewrapping the text. Movement in a different window should have no
effect. Check both notifications between the start and end of a drag.

Use the existing labels, documents, menus and keyboard actions. Keep the
minimum size and leave the legal texts, navigation and stored data alone.
The risks are losing focus or selection on resize, duplicate controls
for VoiceOver and less room to read. Check both widths in each language,
including a selected search result, document switching, copying and
reading to the end. Recheck the empty state with the sidebar narrowed.
These layout checks for [#3](https://github.com/Joncallim/mostlytext/issues/3)
and [#14](https://github.com/Joncallim/mostlytext/issues/14) do not freeze
the catalogue or replace final candidate testing.

### Going back from the licence text to the document picker

On signed build 10, a keyboard reader could search the third-party
notices, dismiss Find, close the licence window and reopen it with
the match intact. Shift-Tab from the text sometimes left the window
itself focused with no visible focus ring. Tab still reached the
picker. Reverse navigation from the picker could also stay on the
scroll bar. Keep those observations distinct from the resize repair.

Trace the first responder and both directions of the key-view loop in
the mounted reader, with and without a search. Only the licence reader
may adjust navigation. When Find is hidden, the picker and selectable
text must remain reachable in both directions. Leave AppKit in charge
of Find while visible. Preserve scrolling, VoiceOver actions, the
selection, ordinary copy and keyboard shortcuts in other windows.
Do not change keyboard preferences, intercept application-wide events
or move focus during layout.

Check first open and reopen, a successful match, compact and full
width, and an actual document change with the arrow keys. Check the
real localized window with keyboard navigation enabled and VoiceOver.
Retest the newly bundled notices in the next signed candidate.

In the [Polish reader on build 10](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-8283370550)
a successful search and reopen preserved the selection. A mounted trace
showed that the reader had no valid next key view. Either direction could
move focus to the window. Recalculating when the bar hid, even on the
next main actor turn, was too early. Check on the reader's two Tab
actions instead. If Find is hidden and the next key view is missing,
ask AppKit to rebuild that window's key-view loop, then use the normal
text action. A focusable scroll bar remains part of native traversal.

The regression test removes the same link after a native search bar
dismissal so the test does not depend on an animation. The separate
window check exercises an actual search and reopen without changing
the links. On the development Release app, pressing Shift-Tab first
reached the selected Polish segment at both widths. Arrow and Space
switched documents. Pressing Tab first cycled through scroll bar,
picker and text. Keep the signed replacement check open.

### Counts in Settings, Snippets, Preview and Commands

The first compiled check on [#3](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-8118491283)
found incorrect singular or plural wording in four messages. The lookup
keys and their consumers are identical on main at `648e2e60` and the
editor integration at `a0ac8551`.

Use the existing app catalog to select the form for the actual count.
Keep the same integer argument, lookup keys and locale selection. Give
English and French explicit forms for the indentation width and skipped
snippets. In Preview, the English verb must agree with the number of
omitted placements. In Commands, the French title needs both the plural
noun and the agreeing participle. Keep the working Japanese and Polish
wording and the existing review status of draft translations.

Verify the compiled messages with one and multiple items, including a
single placement over the Preview limit. Recheck the four languages and
the catalog inventory. These changes do not affect the accepted limits,
document text, installed scripts or user settings. Layout, fluent review
and the final freeze remain separate checks.

The export warning for a formula or diagram inside a link has the same
problem. Both export paths use one key in the ExportService package. Use
that catalog's English and French forms for one or more fragments. The
message must explain that the export preserves the source text. Keep
the fallback behavior unchanged. Check the compiled package in the app
and its copies in Quick Look.

Two French overflow messages have a similar singular error. The folder
replacement preview lists five regions and the export failure lists five
diagnostics. With six, both show “1 autres”. Keep each limit and the five
visible entries. Use a French singular form for the remaining item in
both catalogs. Exercise the five, six and seven item boundaries, including
unresolved resources and unavailable derived content in export errors.

### Command setup failure in the current language

The Commands sheet formats a failed launch through
`TextFilterError.launchFailed`. The alert already translates its title
and the outer sentence. If copying an argument or environment entry fails,
the process group adds an English explanation inside that sentence.

The TextFilters package owns that explanation. Resolve it in its existing
catalog at the point the launch detail becomes a string. Preserve the exact
step identifier, operating system message and any output from the user's
command. Keep the same error cases and process lifetime. No command should
start when setup fails. Exercise both allocation sites with the same error
values that the process group throws, without exhausting memory. Compare
all four compiled languages and check that a real system detail is unchanged.

#### Verification on 24 December 2026

[Original alert](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-8014883779)
and [process test failures](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-8015086677)
are separate observations.

On macOS 26.5.1 arm64 with Swift 6.3.3, the two assertions in
`commandSetupLocalizesItsOwnDetailAndKeepsTheSystemMessage` failed at
`8cc98698` and passed at `eb0ce907`. For each of en, fr, ja and pl, I
compiled the TextFilters catalog with `xcrun xcstringstool compile` and
loaded its language resources as the module bundle for the optimized
TextFilters package. I passed the two allocation errors through their
descriptions and the outer command launch error. All eight messages
matched. The eight system-error controls kept their original bytes.
The translations await language review.

The broader `swift test --force-resolved-versions --filter TextFiltersTests`
run exposed a separate test problem. The original code at `560805bb`
had nine failures with up to 40 simultaneous direct children observed.
The translation build also exposed a wait with no active exit observer
after a failed attempt to reap a live child. The same binary passed
105 tests with `--no-parallel`.

Serializing the cases inside each of seven process suites reduced peak
observed children to eight. Both held-group cases still missed their
one-second ready marker. Creating that file with a shell built-in alone
left one miss. The fixture now supplies the fixed input directly to the
shell. The real child still has to signal readiness and survive until
explicit release. A separate late-waiter case requires confirmed exit
and reaping before waiting with its observer disabled. Time bounds,
inter-suite overlap and explicit concurrent invocations remain in force.

The same 105 tests passed three times with package parallelism enabled
(7.407, 7.571 and 7.029 seconds) and once serially (21.722 seconds).
All runs used the same Debug test binary. Its SHA-256 was
`38867b2bede1c11626e944ec8ab2f5d28c41e05da452e745447d1d578403e22d`.
This measures command error handling and process fixtures. Installed
app language and final command journeys remain separate.

### Duplicating themes in Settings

When a user duplicates a theme, the new name starts with the label they
selected in Settings and uses the same language for the copy suffix. The
button captures both the theme and the view language before starting work.
Duplicate and Import reserve the operation and remember the active selection
before launching the storage task. The model owns cancellation and waits at
shutdown. Termination closes admission before waiting so a queued file picker
callback cannot write a new file after shutdown starts. A later explicit selection always wins, even before the first read.
The picker already distinguishes the two translated high-contrast names
from bundled proper names and custom names. Reuse that distinction only
when suggesting a new name. Existing IDs, theme files, exports and authored
names stay unchanged. A saved copy keeps its name across language changes.

Fit the suffix and collision number within the existing 80 Unicode scalar
limit by removing complete characters. If no character fits, start with
the localized custom-theme label. Continue to use the catalog's existing
import and selection safeguards. No storage format or catalog key changes.

## Historical architecture summary

MacDown 2's user-facing strings live in ten String Catalogs (`.xcstrings`):

- `MacDown2/MacDown2/Localizable.xcstrings` — the app target (views, menus, alerts, panels).
- One per SPM package target that has user-facing strings: `Workspace`, `FileTree`,
  `JSONSupport`, `Contributions`, `TextFilters`, `Diagrams`, `DiagramsD2`, `DiagramsGraphviz`,
  `ExportService` (all under `MacDown2/Packages/MacDownKit/Sources/<Target>/Resources/`).

Each package catalog requires that target to declare `resources: [.process("Resources")]` in
`Package.swift` — without it, SwiftPM does not generate a `Bundle.module` for that target, and
`String(localized:)` calls inside it silently fall back to the English source literal on every
locale, with no build error. This was a real, discovered gap (fixed in PR #110): 8 of 9 package
targets had none of this three components until then.

**Extraction limitation (verified, not assumed):** `xcodebuild -exportLocalizations` only scans
the app target's own sources — it does not scan SPM package sources at all, and it does not
reliably see through custom `View`/function parameters even when correctly typed. Two extraction
mechanisms are used to work around this:

1. For the app target, `xcodebuild -exportLocalizations -project MacDown2.xcodeproj -scheme
   MacDown2 -exportLanguage en` remains the primary tool — it side-effect-updates
   `MacDown2/Localizable.xcstrings` and reports `warning: ... non-literal key` for any bypass.
2. For everything else (packages, and as a fast substitute for the app target when a full
   scheme build is impractical — see "Known local tooling limitation" below), use
   `xcrun xcstringstool extract --modern-localizable-strings --output-format xcstrings --append
   -o <Resources dir> <source files...>`. This performs lightweight source parsing without a
   full build or package resolution, and is the tool of record for catalog maintenance in this
   repository going forward.

**Known local tooling limitation:** on this development machine, `xcodebuild
-exportLocalizations` (and other full-scheme `xcodebuild` invocations) can hang indefinitely at
"Resolve Package Graph" after sustained build activity — a pre-existing local daemon issue,
unrelated to project correctness. CI's `swift build`/`xcodebuild test-without-building` runs are
unaffected. When this hang occurs, `xcstringstool extract` (which does not invoke `xcodebuild` at
all) is the fallback for verifying extraction coverage.

## String Catalog key format (verified empirically)

`String(localized: "text \(x)")` computes its catalog key by replacing each interpolation with a
format specifier that depends on the **static type** of the interpolated value, not a uniform
`%@`:

| Interpolated type | Format specifier |
| --- | --- |
| `String` | `%@` |
| `Int`, `Int64` | `%lld` |
| `Int32` | `%d` |
| `Double` | `%lf` |

(Verified with `swift` directly: `String.LocalizationValue("... \(value) ...")` prints its
resolved `key:` component for each type above.) `SwiftUI.Text("text \(x)")` uses
`LocalizedStringKey` interpolation instead, which was independently observed to use `%@`
uniformly regardless of type (e.g. `Text("Line \(line), column \(column): ...")` → catalog key
`"Line %@, column %@: %@"`). These are two different interpolation protocols; do not assume one's
key format from the other.

## Automatic Grammar Agreement (`^[...](inflect: true)`) — resolution API matters

Foundation's `^[\(count) item](inflect: true)` markup is **only interpreted by
`AttributedString(localized:)`** (and SwiftUI `Text`, which uses the same markdown-attributed
parsing). Plain `String(localized:)` returns the markup unresolved as literal text — this was
found as a real bug in `PreviewContributionAdmission.swift`'s preview-budget diagnostic, which
built the message with `String(localized:)` and stored the raw, unresolved
`^[3 valid placement](inflect: true) exceeded...` markup into a plain `String` field displayed via
`Text(verbatim:)`. Fixed by resolving through `AttributedString(localized:)` and converting to a
plain string (`String(attributedString.characters)`) at the point the diagnostic is constructed,
so the count-correct, locale-correct text is what gets stored.

The catalog key is unaffected by which API resolves it (both read the same
`String.LocalizationValue`). For a locale that doesn't have Foundation's built-in English-style
morphology engine, the catalog needs an explicit plural variation using the standard
`.xcstrings` substitution schema:

```json
"^[%lld valid placement](inflect: true) exceeded the preview budget and remain as authored source" : {
  "localizations" : {
    "fr" : {
      "substitutions" : {
        "arg1" : {
          "argNum" : 1,
          "formatSpecifier" : "lld",
          "variations" : {
            "plural" : {
              "one" : { "stringUnit" : { "state" : "translated", "value" : "%arg emplacement valide ..." } },
              "other" : { "stringUnit" : { "state" : "translated", "value" : "%arg emplacements valides ..." } }
            }
          }
        }
      },
      "stringUnit" : { "state" : "translated", "value" : "%#@arg1@" }
    }
  }
}
```

Verified structurally correct with `xcrun xcstringstool compile <file> --output-directory <dir>
--language <locale>` (compiles to a proper `.stringsdict` with `NSStringPluralRuleType`) — this
is the validation step to rerun after hand-editing any plural entry, since Xcode's own String
Catalog editor is not scriptable.

## Priority locales and review status

Per the epic's acceptance criteria ("at least one shipped non-English locale... without
release-blocking clipping/truncation/untranslated critical UI" and "pluralised strings correct in
at least three materially different plural-rule languages"), three locales have been seeded with
draft translations across the 16 owned catalogs. They cover three different
plural-rule families:

- **French (`fr`)** — CLDR "one" applies to 0 and 1 (differs from English's "one" = 1 only).
- **Polish (`pl`)** — four plural categories (`one`/`few`/`many`/`other`).
- **Japanese (`ja`)** — a single category (`other`); no grammatical plural distinction.

The [inventory](downstream/mostlytext-localization-inventory.json) records
each message's forms and review state. The Preview warning uses an explicit
form even in English because the verb after the noun also changes. A
catalog can compile while an actual message still has the wrong wording.
Check the compiled resources and the installed screens. Fluent review of
the three shipped translations remains a prerequisite for public 1.0.

The remaining priority locales (`zh-Hans`, `zh-Hant`, `de`, `es`, `ko-KR`) are architecturally
ready (same catalog infrastructure) but have no seeded translations yet — this is honestly scoped
as future community/Transifex contribution, not a 1.0 blocker per se, since the acceptance
criteria only requires "at least one" shipped locale plus the three-plural-family check.

## Current translation-exchange contract

The resource layout in `.tx/config` is checked against all current owned catalogs.
Its account/project slugs are placeholders, not verified remote identity. Follow
[the current guide](../docs/LOCALIZATION.md#exchange-translations-without-losing-reviewed-content)
and [the adopted safe exchange contract](downstream/issue-17-handoff.md#safe-transifex-workflow).
A real authorized project and a version-qualified staged canary round trip are
required before synchronization. Preserve source keys/comments, all non-target
locales, placeholder/plural structure and review state. Do not commit returned
catalogs blindly, let stale embedded translations overwrite remote reviews,
put credentials in evidence, or mutate owner language defaults for native QA.
The original legacy source reference is the frozen Git tag recorded in
[AGENTS.md](../AGENTS.md), not a current legacy-reference directory.

## Final string-freeze baseline remains open

The final English source-string set is frozen only after the post-stabilization
E16 review in [RELEASE_SEQUENCE.md](RELEASE_SEQUENCE.md). Record that exact
baseline in the release evidence then; earlier catalog snapshots are historical
and no final baseline is claimed here. Any subsequent application string or UI
change reopens the affected extraction, translation, layout and exact-artifact
checks in the current guide.

### Live file notice choices and mounted layout checks on 23 December

On main `5a8ae5762c7ab73f63a62b515c8175f1cdf80a94`, the action row
in `ExternalFileStatusView` assumed all the translated buttons could
share one line with the explanation. The [combined French
check](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-7991735495)
showed both competing disk choices truncated at 700 points. A second
assumption also failed. A nonblank bitmap could be a placeholder for
a native control in the editor, Settings or a list. The latter two
showed a prohibition symbol in place of the entire view.

Keep the repair inside the existing SwiftUI notice and E16 app tests.
The format, backing identity, authority, composition policy, retry,
save and conflict decisions still belong to the window and controller.
Never duplicate an action while changing layout. Keep the existing
names, accessibility identifiers, source order and button closures.
Wrap after the explanation or between actions when space is short.
Keep all the options reachable in a short window and leave usable
document space. Avoid measuring the file, synchronous I/O or a new
persistent layout state. Sizing is bounded by one message and at most
three actions. Use only the existing local catalog and native controls.

First capture the failed French width using the mounted view. Exercise
the reference and narrow widths, short windows, all four languages,
right-to-left layout, long paths and all actionable file warnings.
Verify actual control names and extents, review the rendered images and
repeat a conflict with a disposable document. Reuse the app's
accessibility traversal, private defaults and document fixtures.
Use an AppKit host for views containing native elements. A missing
control, image or resource fails the check. Keep the diagnostic result
if the host cannot provide a real surface. Reject any layout change
that alters a decision or transfers focus on its own. Run the affected
app tests and the catalog and sink checks before integrating. Retain
VoiceOver listening, signed app and final language review as separate
acceptance requirements.
