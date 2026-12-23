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

### Keep test windows away from the installed recent lists

An earlier test run changed the disposable guest's Recent Folders before
the blocked-launch check. The defaults file changed at 02:40:34 UTC,
before the 02:41:44 launch. Save the interrupted comparison. The old
recovery-fence digest also predated the previous normal startup. Verify
that separate timestamp (02:10:41), preserve the newer fences, then
compare the retry with the original supported preferences restored.

The controlled reproduction adds an opaque four-byte record to a fresh
guest fixture. The encoding round trip passed but cleared that array
when constructing a coordinator. Test windows used the default store
and the ordinary pruning policy. The production app already requests
preservation for the active installation. Supply a new memory store to
each test fixture instead. Leave deliberate persistence tests on their
explicit stores. There is no change to installed retention policy.

| Run | Observed |
|---|---|
| Before, one encoding round trip | Reported success in 0.252 seconds. The guest preference comparison failed at the recent roots array. |
| After, same selection plus installation checks | 5 tests passed in 0.293 seconds. Guest preferences identical. |
| After, 21 foreground suites | 146 tests passed in 111.687 seconds. Guest preferences and session remained byte-identical. |

The exported XML preference digest with the test record was
`ffe8e8254e28b6464ae29a0f3d59d4e5b2bdea15d33df6c04352bb678c42ba6a`.
Before the fix it reverted to
`1691d9b6d4feb5392565f47f1968ff9916177d19b7d3b8a151f9c004f7650b61`.
The guest was reset to that original, unseeded fixture after verification.
