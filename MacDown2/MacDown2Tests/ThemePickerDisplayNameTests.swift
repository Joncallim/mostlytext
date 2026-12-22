import Foundation
@testable import MacDown2
import Testing
import Themes

@Test func highContrastPickerLabelsUseTheCompiledAppCatalogWithoutChangingThemeData() throws {
    let bundle = Bundle.main
    let french = Locale(identifier: "fr")
    let light = try #require(BundledThemes.all.first { $0.id == "high-contrast-light" })
    let dark = try #require(BundledThemes.all.first { $0.id == "high-contrast-dark" })

    #expect(ThemePickerDisplayName.name(for: light, bundle: bundle, locale: french) == "Contraste élevé (clair)")
    #expect(ThemePickerDisplayName.name(for: dark, bundle: bundle, locale: french) == "Contraste élevé (sombre)")
    #expect(ThemePickerDisplayName.menuName(for: light, selectedID: light.id, bundle: bundle, locale: french)
        == "✓ Contraste élevé (clair)")
    let lightFile = try ThemeFile(theme: light)
    let darkFile = try ThemeFile(theme: dark)
    #expect(lightFile.displayName == "High Contrast Light")
    #expect(darkFile.displayName == "High Contrast Dark")

    for theme in BundledThemes.all where theme.id != light.id && theme.id != dark.id {
        #expect(ThemePickerDisplayName.name(for: theme, bundle: bundle, locale: french) == theme.name)
    }
    let imported = lightFile.theme
    #expect(imported.id != light.id)
    #expect(ThemePickerDisplayName.name(for: imported, bundle: bundle, locale: french) == imported.name)
    #expect(ThemePickerDisplayName.menuName(
        for: imported, selectedID: light.id, bundle: bundle, locale: french
    )
        == "    High Contrast Light")
}

@Test func onlyBuiltInDescriptiveNamesAreTranslatedForCopies() throws {
    let theme = try #require(BundledThemes.all.first { $0.id == "high-contrast-dark" })
    let imported = try ThemeFile(theme: theme).theme
    let polish = Locale(identifier: "pl")
    #expect(ThemePickerDisplayName
        .copyName(for: theme, existing: [], locale: polish) == "Wysoki kontrast (ciemny) Kopia")
    #expect(ThemePickerDisplayName.copyName(for: imported, existing: [], locale: polish) == "High Contrast Dark Kopia")
    var custom = imported
    custom.name = "Café" + String(repeating: "x", count: 74) + "e\u{301}"
    let candidate = ThemePickerDisplayName.copyName(for: custom, existing: [], locale: polish)
    #expect(candidate.unicodeScalars.count == 80)
    #expect(candidate.hasSuffix(" Kopia"))
    #expect(candidate.hasPrefix("Café"))
    let numbered = ThemePickerDisplayName.copyName(for: custom, existing: [candidate], locale: polish)
    #expect(numbered.unicodeScalars.count == 80)
    #expect(numbered.hasSuffix(" Kopia 2"))
}

extension ThemeCatalogModelTests {
    @Test func acceptedDeletionFallsBackAndDuplicateMakesAnIndependentCustomTheme() async throws {
        let fixture = try ThemeModelFixture(); defer { fixture.cleanup() }
        let model = try await fixture.start()
        model.duplicate(BundledThemes.light, locale: Locale(identifier: "en"))
        await model.confirmationTask?.value
        let file = try #require(model.customThemes.first)
        #expect(file.theme.name != BundledThemes.light.name)
        #expect(model.controller.current.id == file.theme.id)
        await model.prepareDeletion(file.stableID)
        model.confirmDeletion()
        await model.confirmationTask?.value
        #expect(model.customThemes.isEmpty)
        #expect(model.controller.current == BundledThemes.light)
        #expect(!FileManager.default.fileExists(atPath: fixture.managed(file.stableID).path))
        await model.shutdown()
    }

    @Test func queuedThemeActionsCannotInstallAfterTerminationStarts() async throws {
        for isImport in [true, false] {
            let fixture = try ThemeModelFixture(); defer { fixture.cleanup() }
            let file = try ThemeFile(theme: BundledThemes.light)
            let source = try fixture.external(file)
            let model = try await fixture.start()
            let selection = model.controller.current
            let callback = Task {
                if isImport {
                    model.importTheme(from: source)
                } else {
                    model.duplicate(selection, locale: Locale(identifier: "pl"))
                }
                await model.confirmationTask?.value
            }
            // Termination can revoke the catalog while a picker callback is queued.
            model.cancel()
            #expect(model.status == .stopped)
            #expect(!model.canManage)
            await callback.value
            #expect(model.controller.current == selection)
            await model.shutdown()
            let reopened = try await fixture.start()
            #expect(reopened.customThemes.isEmpty)
            #expect(try Data(contentsOf: source) == file.encoded())
            await reopened.shutdown()
        }
    }

    @Test func simultaneousRequestsAndShutdownDoNotStartASecondInstallation() async throws {
        let fixture = try ThemeModelFixture(); defer { fixture.cleanup() }
        let model = try await fixture.start()
        let theme = model.controller.current
        let language = Locale(identifier: "fr")
        model.duplicate(theme, locale: language)
        #expect(!model.canManage)
        model.duplicate(theme, locale: language)
        await model.confirmationTask?.value
        #expect(model.customThemes.count == 1)
        model.duplicate(theme, locale: language)
        await model.shutdown()
        #expect(!model.isBusy)
        let reopened = try await fixture.start()
        #expect(reopened.customThemes.count == 1)
        await reopened.shutdown()
    }

    @Test func duplicateUsesTheDisplayedHighContrastNameAndPreservesTheSource() async throws {
        let fixture = try ThemeModelFixture(); defer { fixture.cleanup() }
        let model = try await fixture.start()
        let theme = try #require(BundledThemes.all.first { $0.id == "high-contrast-light" })
        let french = Locale(identifier: "fr")
        let name = ThemePickerDisplayName.name(for: theme, locale: french)
        #expect(name == "Contraste élevé (clair)")
        model.duplicate(theme, locale: french)
        await model.confirmationTask?.value
        #expect(model.controller.current.name == name + " Copie")
        let first = try #require(model.customThemes.first)
        let bytes = try Data(contentsOf: fixture.managed(first.stableID))
        #expect(try ThemeFile.decode(bytes).displayName == name + " Copie")
        model.duplicate(theme, locale: french)
        await model.confirmationTask?.value
        #expect(model.controller.current.name == name + " Copie 2")
        #expect(try Data(contentsOf: fixture.managed(first.stableID)) == bytes)
        #expect(theme.name == "High Contrast Light")
        await model.shutdown()
    }

    @Test func anExplicitThemeChoiceAfterDuplicateOrImportWinsBeforeTheFirstSuspension() async throws {
        for isImport in [false, true] {
            let fixture = try ThemeModelFixture(); defer { fixture.cleanup() }
            let source = try fixture.external(ThemeFile(theme: BundledThemes.light))
            let model = try await fixture.start()
            let original = model.controller.current
            let other = try #require(BundledThemes.all.first { $0.id != original.id && $0.appearance == .light })
            if isImport {
                model.importTheme(from: source)
            } else {
                model.duplicate(original, locale: Locale(identifier: "fr"))
            }
            #expect(model.isBusy)
            model.controller.select(other)
            await model.confirmationTask?.value
            #expect(model.customThemes.count == 1)
            #expect(model.affectedThemeID == nil)
            #expect(model.controller.current.id == other.id)
            await model.shutdown()
        }
    }

    @Test func aSingleLongGraphemeDoesNotMakeItsCopyInvalid() async throws {
        let fixture = try ThemeModelFixture(); defer { fixture.cleanup() }
        var theme = BundledThemes.light
        theme.name = "x" + String(repeating: "\u{0301}", count: 79)
        let original = try ThemeFile(theme: theme)
        let source = try fixture.put(original)
        let model = try await fixture.start()
        model.duplicate(original.theme, locale: Locale(identifier: "ja"))
        await model.confirmationTask?.value
        #expect(model.controller.current.name == "カスタムテーマ コピー")
        #expect(model.problem == nil)
        #expect(model.customThemes.count == 2)
        #expect(try Data(contentsOf: source) == original.encoded())
        await model.shutdown()
    }
}
