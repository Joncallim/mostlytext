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

## Preserve dormant folder access without granting it

During the integrated test (`48a05de9`) a restored tab lost two fields
on autosave and normal quit. The guest held a valid 1,020-character
base64 bookmark from signed build 7. The local Release executable had
no team ID. At resolution the guest bookmark agent logged that it could
not get a bundle identifier for the process. The tree remained empty,
which is safe. The coordinator then rebuilt the session from the empty
tree and dropped the bookmark and its display alias. Signing differences
are a plausible trigger, not proof that all resolution failures share it.

Use #486's folder-selection authority in the current integration. Retain
an unresolved bookmark and optional alias as passive, per-tab session
data only. Never open a folder, start access, create a bookmark from the
alias or use a different identity when resolution fails. Restore still
resolves through the security-scoped API on a later launch. A new folder
request, explicit clearing, changed association or different tab must
supersede passive data. A resolved tree continues through the identity
checks that prevent a replaced path from acquiring authority.

The earlier design for removing deleted **recent** folders does not
govern this tab's session data. No change to recents, source migration,
catalog permissions, sidebar access or the on-disk version. Reproduce
the failed session round trip with an unresolvable token, both with and
without an alias. Verify a real guest session and an authorized signed
reader, as well as explicit changes and the existing retargeting tests.

### Publication ordering

The coordinator also suspends while persisting recovery. A folder choice
can change during that gap without starting another save. Test a replacement
and an explicit clear at the existing recovery hook. Prepare document data
before the suspension as today. Resolve the two folder fields from each
still-current controller only at the last synchronous publication step,
after document, identity and order checks. Keep pending Welcome records
unmodified. Retain the same path/selection checks and no extra access.
