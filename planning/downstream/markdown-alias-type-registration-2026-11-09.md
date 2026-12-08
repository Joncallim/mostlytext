# Markdown alias type registration

## Owner summary

MostlyText already opens `.mdown`, `.mkd` and `.mkdn` in its own format
registry, but Finder may not identify those files as Markdown. The app's
document declaration lists the extensions alongside the system Markdown type;
macOS ignores that legacy extension list when a content type is present. This
change gives the three aliases an app-owned type that conforms to the system
Markdown type and advertises them as one editable document kind. It does not
change the `.md`/`.markdown` mapping or take ownership of the system type.

## Source and platform basis

Apple's [document-type key reference](https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/CoreFoundationKeys.html)
states that `LSItemContentTypes` takes precedence over
`CFBundleTypeExtensions`. Apple's [type-declaration guide](https://developer.apple.com/documentation/uniformtypeidentifiers/defining-file-and-data-types-for-your-app)
describes exported types, their conformance and filename tags, and cautions
against redeclaring a system type. MostlyText therefore keeps
`net.daringfireball.markdown` as the primary system content type and exports
`app.mostlytext.markdown-alias` only for the three otherwise unrecognized
extensions. The alias conforms to the system Markdown type, which on the
inspected macOS 26.6 host conforms to `public.data` and `public.content`.

Before this change, a Foundation `UTType(filenameExtension:)` read on that host
returned `net.daringfireball.markdown` for `md` and `markdown`, but dynamic
types for `mdown`, `mkd` and `mkdn`. This observation is host-specific and is
not proof of what an installed MostlyText build will register elsewhere.

`CFBundleDocumentTypes` now explicitly names the alias UTI alongside the
system Markdown UTI. The app's existing `Editor` role, `Default` handler rank,
five extension list and first-party format registry remain unchanged. The
duplicate human-readable description uses the existing `Markdown Document`
label; no new translated copy is claimed.

## Verification and remaining native check

The app metadata test asserts the exact system/alias relationship, alias tags,
handler role/rank and unchanged extension set. It also rejects accidental
redeclaration of the system Markdown type. The package manifest mirrors the
two declared content types.

### Finder preview registration

In private signed alpha `71c2c6f2`, macOS 26.5.1 identified the three alias files
as `app.mostlytext.markdown-alias` and offered MostlyText in Open With. Finder
Space showed generic literal text for all three. The same Markdown content in
`.markdown` opened a MostlyText preview with a formatted table and static math.
The signed extension listed only `net.daringfireball.markdown` as a preview type.

The extension now lists both Markdown types, following Apple's
[Quick Look provider declaration](https://developer.apple.com/documentation/quicklookui/qlpreviewprovider).
The existing provider, selected-file policy, rendering and fallback serve both
types. The packaged-app test compares the compiled provider types with the
app's declared Markdown types. The hosted Finder regression uses the same
Markdown body and a unique heading for each of four extensions. It checks
their detected types, Open With and provider-owned formatted output while
the app is closed.

The [first integrated Finder run](https://github.com/Joncallim/mostlytext/actions/runs/48127817542)
passed the three alias previews and production renderer test but failed the
`.markdown` control. Its captured Quick Look WebView already contained the
correct fixture heading, formatted table, math image, and `MostlyText` as a
static text value. The alias test now uses exact accessibility matching for
both the brand and the heading inside that WebView, with the existing bounds.
An earlier capture showed a loading indicator with no WebView; these receipts
do not establish a bound on Finder's cold presentation time.

On a clean test desktop, install the final app and
check `UTType(filenameExtension:)`, Finder Kind, Open With, Get Info, document
icon and Quick Look for each of the five extensions in light and dark Finder.
Test the installed, signed candidate again before closing MostlyText #7 or
#16; source metadata and an app test do not establish Finder registration.
