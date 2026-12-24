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
