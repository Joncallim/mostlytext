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

## Priority locales: current status

Per the epic's acceptance criteria ("at least one shipped non-English locale... without
release-blocking clipping/truncation/untranslated critical UI" and "pluralised strings correct in
at least three materially different plural-rule languages"), three locales have been seeded with
real (maintainer/AI-authored, not yet professionally reviewed) translations across all ten
catalogs, chosen specifically to cover three materially different CLDR plural-rule families:

- **French (`fr`)** — CLDR "one" applies to 0 and 1 (differs from English's "one" = 1 only).
- **Polish (`pl`)** — four plural categories (`one`/`few`/`many`/`other`).
- **Japanese (`ja`)** — a single category (`other`); no grammatical plural distinction.

The one pluralized string in the app (`PreviewContributionAdmission`'s preview-budget diagnostic)
has explicit, verified-compiling plural variations for all three.

**Translation quality disposition:** these are functional, complete-coverage translations
authored without native-speaker/professional QA. They satisfy the epic's letter (a real,
non-English locale is fully exercisable; plural rules are exercised in three families) but not a
production-quality bar. **Native-speaker review of fr/pl/ja is a pre-1.0 release prerequisite**,
tracked the same way as E15's carried-forward icon/VoiceOver prerequisites — it does not block
engineering work, but it must be cleared before a production 1.0 ships.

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
