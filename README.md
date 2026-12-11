# MostlyText

A native macOS text and Markdown editor, built with Swift, SwiftUI and TextKit 2.
MostlyText continues the MacDown lineage, with a rewritten application and a
modular Swift package core. The command-line executable is `mostlytext`.

**Status: source-only testing alpha.** Merged source and passing automated checks
do not establish readiness in the macOS app or a signed, notarized release.
Editing, export and accessibility workflows still need native verification.
Migration from an existing installation, localization, performance and the exact
release files also remain to be verified.

- Website: [mostlytext.app](https://mostlytext.app)
- Website source: [Joncallim/mostlytext-site](https://github.com/Joncallim/mostlytext-site)
- Engineering backlog: [MostlyText issues](https://github.com/Joncallim/mostlytext/issues) ([old-to-new number map](planning/ISSUE_TRANSFER_MAP.md))
- [Repository migration contract](planning/downstream/mostlytext-repository-migration-2026-11-03.md)
- [Installation, CLI and migration guide](docs/INSTALLATION_AND_MIGRATION.md)
- [Current acceptance status](planning/ACCEPTANCE_STATUS.md) and [identity handoff](planning/IDENTITY.md)
- [Historical release evidence](planning/RELEASE_EVIDENCE.md)
- [Security policy](SECURITY.md): report vulnerabilities privately, not in a public issue

## Build the application and CLI

Requires macOS 26+, Xcode 26 with Swift 6.2+, and XcodeGen. Run the commands below
from the repository root.

The application scheme is `MacDown2`; the CLI scheme is `MostlyTextCLI` and
produces `mostlytext`. The product is MostlyText. Internal target and package
paths, along with selected legacy identifiers needed for compatibility, are
retained as documented in the [identity handoff](planning/IDENTITY.md).

```sh
cd MacDown2
xcodegen generate
cd ..
bash MacDown2/scripts/pin-xcode-package-versions.sh
xcodebuild -project MacDown2/MacDown2.xcodeproj -scheme MacDown2 \
  -configuration Release -destination 'platform=macOS' \
  -onlyUsePackageVersionsFromResolvedFile build
xcodebuild -project MacDown2/MacDown2.xcodeproj -scheme MostlyTextCLI \
  -configuration Release -destination 'platform=macOS' \
  -onlyUsePackageVersionsFromResolvedFile build
bash MacDown2/scripts/pin-xcode-package-versions.sh --check
```

Build and test the package with its committed dependency versions:

```sh
cd MacDown2/Packages/MacDownKit
swift build --force-resolved-versions
swift test --force-resolved-versions
```

Use Release builds when judging responsiveness. To test the app and its UI, use
the protected verification inputs and separate test account required by the
isolation scripts and [release hardening](planning/RELEASE_HARDENING.md).

## Source layout and history

`MacDown2/` contains the application, CLI, tests and packages. `planning/` records
architecture, acceptance and historical evidence; `design/` contains brand assets.
`compliance/` contains the dependency inventory, notices and source obligations.
Original MacDown source is retained under the read-only historical tag
[`macdown-original-reference-3e2a2bf1`](https://github.com/Joncallim/mostlytext/tree/macdown-original-reference-3e2a2bf1);
there is no `legacy-reference/` directory in the current tree. `website/`
is an earlier planning draft; the maintained public website has its own repository.

The full application history was imported from `Joncallim/macdown_2` at
`8be8ad4158f6fee5ad8bd40337e118054177cfa8`. The tag
`macdown-2-lineage-2026-11-03` records that boundary. Existing tags are preserved.
The 17 open engineering issues were transferred with redirects and discussions;
[their number map](planning/ISSUE_TRANSFER_MAP.md) preserves traceability. GitHub
release assets and workflow-run records remain at their original URLs. Historical alpha release files remain in the
[original repository](https://github.com/Joncallim/macdown_2/releases).

For catalog ownership, compiler coverage and translation exchange, use the
[localization maintenance guide](docs/LOCALIZATION.md).

## License and attribution

MostlyText's application source remains under the [MIT License](LICENSE).
The original MacDown copyright and later contributors' attribution are retained.
Third-party components keep their own terms in [the generated notices](compliance/generated/THIRD_PARTY_NOTICES.md).
The separately maintained website has its own license; its terms are not changed
by this application migration.
