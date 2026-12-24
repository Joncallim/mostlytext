# Open an existing workspace when a custom theme breaks

The [theme contract](https://github.com/Joncallim/mostlytext/issues/7)
requires a same-appearance fallback. [Migration](../../whole-install-migration.md)
requires a safe, complete copy before a new owner starts.
[The unversioned file on builds 6 and 7](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-7976914086)
was an extra, unsupported `harbour.json`. Retain that review and its
verified file identity. This change is for a different case, a damaged
entry in the normal UUID catalog after migration.

Reviewed against main `411216c0`, the pending installation repair in
[#488](https://github.com/Joncallim/mostlytext/pull/488) and the save
changes through `220c1e23` in [#491](https://github.com/Joncallim/mostlytext/pull/491).

## Boundary

Startup currently calls the migration decoder before it knows whether
paths have already been acknowledged. This can prevent the catalog and
its bundled fallback from running at all. Keep the same startup owner,
installation lock and journal. Distinguish two cases using the existing
validated paths marker for the published generation.

* Keep strict inspection during initial copying, adoption, publication,
  relocation and pending path acknowledgment. Reject unknown records.
  Preserve originals and report a staged problem without exposing a
  private path. Do not infer completion from the presence of a folder.
* Only on a later launch with completed migration and acknowledged paths
  may the normal catalog handle a broken entry at its own exact lowercase
  UUID filename. Never return invalid content as a theme. Keep the strict
  review for unrelated filenames, unsupported versions and structurally
  unrecognised unversioned objects. Retain directory and file bounds, link
  refusal, ownership, identity, read and change checks on both paths.

All other stores and recovery admission keep their existing checks.
Startup stays read-only for theme files and selections. The existing
catalog validates entries again, reports failures and omits invalid
choices. The existing appearance controller can use the matching bundled
fallback, keep the other slot intact and accept a corrected file on
reload. No replacement, migration, deletion, new format, alternate path,
observer, permission or additional dependency is needed.

## Evidence required

First exercise the real startup controller with a completed isolated
installation and a selected theme of the current version. Damage a color
and verify the resulting phase, readiness count, session, bytes, choices
and catalog. Include a truncated entry and both appearances. Keep a
healthy sibling and restore the original good bytes. Check that first
adoption, foreign and future data, symlinks, hard links, changed files
and limits still refuse where required. Verify ordinary installed launch
separately from the controller, and keep signed candidate checks separate.

## Findings on 24 December 2026 UTC

* The first Release run on macOS 26.6.2 (25G83) failed both cases in
  [the startup regression](https://github.com/Joncallim/mostlytext/commit/0dc2c85297455c540c2f5b7d29cc54f8e71962fd).
  Removing the closing brace from a light theme or making the dark
  background translucent each made the entire workspace unavailable.
  Startup stopped at `.blocked` before catalog diagnostics could run.
  [Issue #7](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-8024515752)
  records the reopened requirement.
* [The first fix](https://github.com/Joncallim/mostlytext/commit/4121cb7f01fd5010cf6986a0c2ba4c88f7a3b7b5)
  uses both existing markers. A completed installation on its own is
  insufficient. The paths marker must match the recorded generation.
  Only the production catalog's exact managed names qualify. No unreadable
  file, unsupported schema, ambiguous version, over-limit input, link or
  foreign record gets the damaged-entry treatment.
* A second review tried `"tokenStyles":[]`. The package failed to admit
  the established catalog. In the [mounted cases](https://github.com/Joncallim/mostlytext/commit/d201ac6d0fb79c3ca28c12d2cba75a43bed555cf),
  this variant still blocked startup. Both original cases passed. Removing
  the paths acknowledgment correctly prevented opening until repair.
* Scanning arrays exposed a separate classification error on
  `"tokenStyles":[keyword]`. The first package run reported two issues,
  at the syntax check and the installation boundary. The
  [final change](https://github.com/Joncallim/mostlytext/commit/482d482cd3e42359e4d2c143c59ebbc0ab41c232)
  scans all nested keys and the depth limit before the existing JSON
  parser and shape check. It accepts neither array as a theme. It keeps
  the scanner bounded and distinguishes malformed JSON from intact,
  unknown records. The focused independent source review found no
  remaining P0–P2 in that change.

Run `swift test --force-resolved-versions -c debug --no-parallel --disable-xctest --filter ThemesTests`
in MacDownKit. Run `InstallationStartupTests` and `InstallationBookmarkTests`
in an isolated app session. Keep the app's real domain out of the
controller fixtures. Check both appearances, the unaffected sibling,
the unchanged damaged bytes and preferences, and reload after repair.

| Log in the local run record | SHA-256 |
|---|---|
| Initial two failures, Release | `2b2742484796cf2c7e5aa4067bf713269c96d899cd9e97c8e9d3e4f544e084a2` |
| Empty array, Debug | `676191b723e78ac82b960fcd6d07be2520140beac3eacb2c37ee63e863a0e152` |
| Empty array, Release, alongside the separate passing button cases | `0acaafa9fe226af82a46ecfb1ddc3dbd0560b136321d4f16f5b93a0d2f9a9ae0` |
| Malformed array, Debug | `74ab03a18d6f60ac5b342fa7d57e6d9777c9a45ff17e9bdae49d66681db81bb8` |
| 157 passing theme tests in 18 suites, Debug | `0848e7e1da075d0727481ddddc511ca889c542b77b52358fa0bff7e425abba56` |

## Mounted and ordinary startup checks

[4137b5fd](https://github.com/Joncallim/mostlytext/commit/4137b5fdff47257885173e410ce15f6ee1ab1253),
tree `6000addc429897364b2d24082033c85f0fa8f2c7`, macOS 26.6.2 (25G83)
on arm64 in a disposable account. The Release package selection passed
190 tests in 23 suites. The [mounted Release app](../document-save-2026-12-23/retry.md)
passed 33 tests in six suites covering startup, bookmarks, session
consumption, quit and recovery. This includes refusal without paths
acknowledgement, fallback for both appearances, safe omission of a
known damaged entry and repair without changing the user's choices.

The separate ordinary Release app used the development update policy
and local ad hoc signatures. The first copy failed deep verification
at the embedded Sparkle framework before launch. The replacement used
the same unsigned inputs and signed the nested components inside out
in the release script's order. Both sides checked the final copy with
`codesign --verify --deep --strict`. Install under the guest's
Applications directory, with no file sharing, no launch overrides and
SIP and Gatekeeper enabled. The test account contained synthetic legacy
data from earlier package tests. Preserve that data at first adoption.
This exercises an established installation after adoption.

1. Open `Recovery window.md` with a Markdown heading, CRLF, accent
   and emoji, 92 UTF-8 bytes. Select two managed themes, mint in
   light appearance and plum in dark. Between quits, damage or replace
   only the indicated entry. Relaunch the ordinary app each time.
2. Check the editor and Preview backgrounds at the same two empty
   locations. At each quit compare the document, saved identity, caret
   (UTF-16 offset 89), installation records, appearance selections,
   sibling theme and exact test input, including a deliberately absent
   entry. All 11 checks passed. Colors below are observed RGB channels
   at the two sample points. These are controls for fallback and repair.
3. An unversioned `harbour.json` outside those managed names still
   required review. Reveal selected it in Finder. Retry with the file
   in place stayed blocked. Move it aside and retry in the same process.
   The window opened in plum. The file retained its original bytes.

| Sequence | Editor | Preview |
|---|---|---|
| Light healthy and repaired | 166,245,219 | 166,245,219 |
| Light missing closing brace | 255,255,255 | 255,255,255 |
| Dark healthy and after either repair | 69,18,66 | 69,17,66 |
| Dark translucent, empty array, malformed array or deleted | 45,45,45 | 45,45,45 |
| Retry after moving the foreign file | 69,18,66 | 69,17,66 |

| Material | SHA-256 |
|---|---|
| Ordinary executable | `2958e00de7616e881b63b72709224e23eb7ca0a9dbda9715ca8f26ae777973d6` |
| Transfer archive | `d87d13e24ea750318f3735de7bb90fb3ac975e12ad8a66c282976f4bee1357eb` |
| Document | `9f7c9bd562a22babfb38421b7dee013b8c96bc62c18220ca2f214f7741111180` |
| Foreign entry | `5fd738b2c93471151c7e6316e59dee8ac0784ca29dacf4fd7145e8240a40de25` |
| Release package log | `00241f7a3ec7f1fcf38de357c2c5c1b89d815b201f4a228f75364e047f3e8ca3` |
| Mounted startup log | `bb3779ac5d8e3c5c40929d56549f54c03f1665ab96501d2a81721c55ce052869` |
| Pixel log with raw capture digests | `ea6a431b0225c94b910469a551796a00ceab58a60153aa6f9cb8dd7b1f76ef3c` |

Repeat installation and migration on the exact signed candidates.
The ad hoc build provides no Developer ID, notarization or distribution
verdict.
