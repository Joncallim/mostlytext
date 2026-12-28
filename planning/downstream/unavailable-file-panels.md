# Keep the document open when macOS cannot create a file panel

## Owner summary

When the system cannot supply an Open or Save window, MostlyText must leave the
document and its destination alone. The user can repeat the command once the
system is available. Handle a missing panel before using it for opening,
choosing a folder, granting Preview access, saving or exporting. Keep the same
native dialogs on success. This does not shorten the wait inside AppKit or
repair its underlying service. The separate SwiftUI theme import and export
controls use system-managed pickers and remain unchanged.

## Reason for this change

The [Intel app run](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-8167015617)
at `0a5abbb6` timed out during real panel initialization five times. Save
configuration reads returned empty values. During the validated export test
the process dereferenced zero in `swift_getObjectType` when it first passed
the panel to the filename interface. That route is a controlled exercise
of the disabled export path. Ordinary Export also passes a panel to this
interface. All seven direct panel constructors across the three files
are unchanged between signed build 8, main `b0ad0f12` and the parser work at `e817739f`.

A noninteractive experiment with an Objective-C initializer returning
`nil` reached configuration through a direct Swift initializer with an
optional cast in both Debug and optimized builds. The compiler can assume
the imported nonfailing initializer succeeds. Calling the same initializer
through a failable Objective-C protocol preserved the check in both builds.
This establishes a way to handle the missing result. It cannot explain
the initial service timeout.

## App ownership and failure behavior

Only the app's main actor creates panels. The panel factory receives the two
native class types, calls the Objective-C initializer with its failure
case represented explicitly and returns an optional panel. The types are
scoped to each operation or provider. No global handler or runtime method
replacement is needed. Log a construction failure without the document name,
path or contents.

- A missing panel ends the request through the existing cancellation path.
  Do not configure a panel, announce readiness, start a sheet, fall back to
  another window, resume a pending continuation or grant access.
- The current file, draft, undo history and dirty state remain authoritative.
  Save As cannot capture a destination and neither export path can publish.
  Both export paths release their busy state so the command can be retried.
- On success the existing window, content types, filename, extension,
  permissions, close observers and cancellation rules remain in charge.
  The validated export command stays disabled in ordinary builds.

## Verification

Use a test-only Objective-C subclass whose initializer returns no panel,
without starting the system service. Exercise both types and each caller,
including repeated attempts. Keep the existing real sheet assertions and
require a real panel for every native filename check. Retain the original
time limits. Run the affected app suites on a fresh Mac host, then review
the complete app run and both compliance checks. The original Intel failure
stays open until the evidence supports a disposition.

On an installed candidate, open a file and a folder. Save As with a repeated
extension and try cancelling a dirty close. Check a document-relative
Preview permission prompt and cancel and complete ordinary HTML and PDF
exports. Confirm the sheet belongs to the original window and that a second
export is available after dismissal. These remain #5, #11 and #8 checks.
