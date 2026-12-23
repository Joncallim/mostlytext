# Preserve access to migration review on macOS 26

## Failure and decision

[Issue #4](https://github.com/Joncallim/mostlytext/issues/4#issuecomment-7975223995)
requires safe startup with existing data. The unsupported-theme case now
has a second failure on 7 after the successful 6 to 7 upgrade. The same
4,102-byte unversioned JSON outside the managed catalog permits startup.
Inside it, a clean launch terminates while trying to show the review window.
The valid custom theme, three drafts and underlying files survive. A
successful refusal without an accessible way to continue is insufficient.

On main `f68b7db19d4c6b0953acd55e2d4863628b9691d6`, the AppKit window
requests 590 by 540 points. The SwiftUI root reports different ideal sizes
for progress, optional import, preserved review and blocked states. The
trace shows the host animating a window resize after layout and invalidating
the safe area and constraints until AppKit raises an exception.

* Keep one size owner. Give the existing AppKit window its fixed content
  rectangle throughout startup. Keep the inner SwiftUI review layout able
  to wrap text and preserve keyboard access to Retry and Quit. Exercise
  the progress → blocked → retry and preserved-review paths while mounted.
* Display the existing localized invalid-theme explanation for a rejected
  installed file and identify what to move. Only offer a Finder reveal for
  an ordinary installed file. Never suggest editing an unpublished journal
  copy. Generic failures still refuse startup. No automatic changes to the
  invalid file, preferences, missing/unknown formats or selection.
* Keep the published installation, owner lock, version checks and
  application startup coordinator. A failed attempt must remain quittable
  without saving a session. Revalidate on explicit retry. Do not start
  document stores, commands or updates while admission is blocked.
  No polling, alternate profile, new storage schema or new dependency.
* Verify the failing frame transition and the unchanged bytes in isolated
  macOS, including a second refusal, moving the unsupported test file,
  successful recovery and repeat startup. Run the startup suite, language
  checks, locked builds, affected hosted jobs and review. Keep the signed
  negative receipts and require a later signed rerun on corrected code.

### Review correction before integration

A second test at `7eb18d44` found the generic Finder action could expose
the private staging directory on a rejection. It observed a temporary
`installation-stage-…/Source` path where no URL should be offered.
Publish the review folder only after the transaction completes and clear
both review references before a retry.

The original all-files enumeration also trusted the path before validating
the files. A missing optional Themes directory may stay absent. Reuse the
existing Themes module's no-follow owned-directory descriptor, catalog
limits, stable bounded reads and fingerprint checks. Do not create a
directory, mutate any file or start catalog observation. Keep this
installation check stricter than interactive catalog discovery for
unsupported non-UUID JSON. A file review can identify only a single
regular file. Revalidate its original directory, identity and contents
before offering it to Finder. A refused or changed path cannot be used
to move or write anything. No other catalog behavior should change.
