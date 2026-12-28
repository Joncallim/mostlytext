import AppKit
import AppSettings
import Foundation
@testable import MacDown2
import Testing
import Themes

extension InstallationStartupTests {
    @Test func blockedReviewKeepsTheMigrationWindowsContentSize() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let source = try InstallationPreferences(application: nil, workspace: nil)
        let startup = fixture.controller(beforeOpening: { throw LegacyMigrationFailure.busy }, source: { source })
        let controller = LegacyImportWindowController(startup: startup)
        let window = try #require(controller.window)
        defer { window.close() }
        let content = try #require(window.contentView)
        let expected = NSSize(width: 590, height: 540)
        controller.showWindow(nil)
        for _ in 0 ..< 2 {
            await startup.begin()
            #expect(startup.phase == .blocked && startup.canQuitWithoutSession)
            for _ in 0 ..< 4 {
                content.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(70))
            }
            #expect(window.isVisible)
            #expect(content.bounds.size == expected)
        }
        #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
    }

    @Test func rejectedThemeOnlyIdentifiesTheUnchangedPublishedFile() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let source = try InstallationPreferences(application: ["legacy": true], workspace: nil)
        let locations = try await publish(fixture, source)
        let file = try unsupportedTheme(in: locations.themes)
        let bytes = try Data(contentsOf: file)
        let controller = fixture.controller { source }
        var ready = 0
        controller.didBecomeReady = { ready += 1 }
        for _ in 0 ..< 2 {
            await controller.begin()
            #expect(controller.phase == .blocked && controller.canQuitWithoutSession && ready == 0)
            #expect(controller.locations == nil && controller.optionalImport == nil)
            #expect(controller.rejectedTheme?.currentURL?.path == file.path)
            #expect(try Data(contentsOf: file) == bytes)
            #expect(try fixture.publisher.snapshot().digests == source.digests)
        }

        let rejected = try #require(controller.rejectedTheme)
        let saved = fixture.root.appendingPathComponent("saved.json")
        try FileManager.default.moveItem(at: file, to: saved)
        try bytes.write(to: file)
        #expect(rejected.currentURL == nil)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: saved)
        #expect(rejected.currentURL == nil)
        await controller.begin()
        #expect(controller.phase == .blocked && controller.rejectedTheme == nil && ready == 0)

        try FileManager.default.removeItem(at: file)
        await controller.begin()
        await controller.begin()
        #expect(controller.phase == .ready && ready == 1 && controller.rejectedTheme == nil)
        #expect(try Data(contentsOf: saved) == bytes)
        #expect(try fixture.publisher.snapshot().digests == source.digests)
    }

    private func publish(_ fixture: Fixture, _ source: InstallationPreferences) async throws
        -> ApplicationStorageLocations {
        let controller = fixture.controller { source }
        await controller.begin()
        try #require(controller.phase == .ready)
        return try #require(controller.locations)
    }

    @Test func rejectedStagedThemeNeverExposesAStagingOrSourcePath() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let file = try unsupportedTheme(in: fixture.old.appendingPathComponent("Themes", isDirectory: true))
        let bytes = try Data(contentsOf: file)
        let source = try InstallationPreferences(application: ["legacy": true], workspace: nil)
        let controller = fixture.controller { source }
        var ready = 0
        controller.didBecomeReady = { ready += 1 }
        let files = FileManager.default
        for _ in 0 ..< 2 {
            await controller.begin()
            #expect(controller.phase == .blocked && controller.canQuitWithoutSession && ready == 0)
            #expect(controller.rejectedTheme == nil && controller.locations == nil)
            #expect(controller.rejectedInputTheme?.name == "harbour.json")
            #expect(controller.rejectedInputTheme?.fromDevelopment == true)
            #expect(controller.reviewDirectory == nil && controller.optionalImport == nil)
            #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
            #expect(try Data(contentsOf: file) == bytes)
            let entries = try files.contentsOfDirectory(atPath: fixture.final.path)
            #expect(entries.filter { $0.hasPrefix("installation-stage-") || $0.hasPrefix("retired-plan-")
                    || $0 == "installation-plan.json"
            }.isEmpty)
        }

        let saved = fixture.root.appendingPathComponent("saved.json")
        try files.moveItem(at: file, to: saved)
        await controller.begin()
        #expect(controller.phase == .ready && ready == 1 && controller.rejectedTheme == nil)
        #expect(controller.rejectedInputTheme == nil)
        #expect(try Data(contentsOf: saved) == bytes)
        #expect(try fixture.publisher.snapshot().digests == source.digests)
    }

    @Test func preflightChecksCurrentThemesButOnlyPreservesInactiveDevelopmentFiles() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let files = FileManager.default
        let source = try InstallationPreferences(application: ["development": true], workspace: nil)
        let inactive = try unsupportedTheme(in: fixture.old.appendingPathComponent("Themes", isDirectory: true))
        let original = try Data(contentsOf: inactive)
        let current = fixture.final.appendingPathComponent("State", isDirectory: true)
        for folder in [fixture.final, current] {
            try files.createDirectory(at: folder, withIntermediateDirectories: false,
                                      attributes: [.posixPermissions: 0o700])
        }
        let folder = current.appendingPathComponent("Themes", isDirectory: true)
        let rejected = folder.appendingPathComponent("current.json")
        try files.moveItem(at: unsupportedTheme(in: folder), to: rejected)
        let controller = fixture.controller { source }
        await controller.begin()
        #expect(controller.phase == .blocked && controller.rejectedTheme == nil)
        #expect(controller.rejectedInputTheme?.name == "current.json")
        #expect(controller.rejectedInputTheme?.fromDevelopment == false)
        #expect(!files.fileExists(atPath: fixture.final.appendingPathComponent("installation-plan.json").path))
        #expect(try Data(contentsOf: rejected) == original)

        let valid = try ThemeFile(theme: BundledThemes.dark).encoded()
        try valid.write(to: rejected)
        await controller.begin()
        #expect(controller.phase == .preservedReview && controller.hasSeparateDevelopmentBackup)
        #expect(controller.rejectedInputTheme == nil && controller.rejectedTheme == nil)
        let locations = try #require(controller.locations)
        #expect(try Data(contentsOf: locations.themes.appendingPathComponent("current.json")) == valid)
        #expect(try Data(contentsOf: locations.preservedDirectory
                .appendingPathComponent("Themes/harbour.json")) == original)
        #expect(try Data(contentsOf: inactive) == original)
        #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
    }

    @Test func olderUnpublishedPlanCannotDuplicateTheRejectedThemeStage() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let file = try unsupportedTheme(in: fixture.old.appendingPathComponent("Themes", isDirectory: true))
        let source = try InstallationPreferences(application: ["development": true], workspace: nil)
        let installation = try InstallationMigration(
            developmentDirectory: fixture.old,
            developmentImportJournal: fixture.root.appendingPathComponent("OldImport", isDirectory: true),
            currentDirectory: fixture.final.appendingPathComponent("State", isDirectory: true),
            destinationDirectory: fixture.final, applicationDomain: fixture.app, workspaceDomain: fixture.workspace
        )
        // Reproduce a build 8 interruption after copying but before publication.
        let previous = try await installation.prepare(sourcePreferences: source,
                                                      currentPreferences: fixture.publisher.snapshot())
        await installation.close()
        let staged = previous.locations.themes.appendingPathComponent("harbour.json")
        let bytes = try Data(contentsOf: file)
        let files = FileManager.default
        let before = try files.contentsOfDirectory(atPath: fixture.final.path)
        #expect(before.filter { $0.hasPrefix("installation-stage-") }.count == 1)
        let controller = fixture.controller { source }
        for _ in 0 ..< 2 {
            await controller.begin()
            #expect(controller.phase == .blocked && controller.rejectedTheme == nil)
            #expect(controller.rejectedInputTheme?.name == "harbour.json")
            #expect(controller.rejectedInputTheme?.fromDevelopment == true)
            let after = try files.contentsOfDirectory(atPath: fixture.final.path)
            #expect(after.filter { $0.hasPrefix("installation-stage-") }.count == 1)
            #expect(try Data(contentsOf: staged) == bytes)
            #expect(try Data(contentsOf: file) == bytes)
            #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
        }
        let saved = fixture.root.appendingPathComponent("saved.json")
        try files.moveItem(at: file, to: saved)
        await controller.begin()
        #expect(controller.phase == .ready && controller.rejectedInputTheme == nil)
        #expect(try Data(contentsOf: staged) == bytes)
        #expect(try Data(contentsOf: saved) == bytes)
        #expect(try fixture.publisher.snapshot().digests == source.digests)
    }

    @Test func missingThemesAreOptionalButLinkedOrOverfullDirectoriesBlockStartup() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let source = try InstallationPreferences(application: nil, workspace: nil)
        let locations = try await publish(fixture, source)
        let folder = locations.themes
        let files = FileManager.default
        let other = fixture.root.appendingPathComponent("Missing", isDirectory: true)
        try files.createSymbolicLink(at: folder, withDestinationURL: other)
        #expect(throws: (any Error).self) {
            try InstallationContentAdmission.validate(locations, preferences: source)
        }
        try files.createDirectory(at: other, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        #expect(throws: (any Error).self) {
            try InstallationContentAdmission.validate(locations, preferences: source)
        }
        try files.removeItem(at: folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        for index in 0 ..< 1024 {
            try Data().write(to: folder.appendingPathComponent("entry-\(index)"))
        }
        try InstallationContentAdmission.validate(locations, preferences: source)
        try Data().write(to: folder.appendingPathComponent("one-too-many"))
        #expect(throws: (any Error).self) {
            try InstallationContentAdmission.validate(locations, preferences: source)
        }
    }

    @Test func unacknowledgedPathsStillRequireAnIntactManagedTheme() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let source = try InstallationPreferences(application: ["legacy": true], workspace: nil)
        let locations = try await publish(fixture, source)
        let marker = fixture.final.appendingPathComponent("installation-paths.json")
        try FileManager.default.removeItem(at: marker)
        let selected = try ThemeFile(theme: BundledThemes.dark)
        let url = try damagedEntry(selected, beside: ThemeFile(theme: BundledThemes.light), in: locations.themes)
        let startup = fixture.controller { source }
        await startup.begin()
        #expect(startup.phase == .blocked && startup.locations == nil)
        #expect(startup.rejectedTheme?.currentURL?.path == url.path)
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        try selected.encoded().write(to: url)
        await startup.begin()
        #expect(startup.phase == .ready)
        #expect(FileManager.default.fileExists(atPath: marker.path))
    }

    enum Damage: CaseIterable { case truncated, translucentBackground, wrongContainer }

    @Test(arguments: Damage.allCases)
    func damagedManagedThemeFallsBackOnRelaunch(_ damage: Damage) async throws {
        let appearance: ThemeAppearance = damage == .truncated ? .light : .dark
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let source = try InstallationPreferences(application: ["legacy": true], workspace: nil)
        let locations = try await publish(fixture, source)
        let light = try ThemeFile(theme: BundledThemes.light)
        let dark = try ThemeFile(theme: BundledThemes.dark)
        let broken = appearance == .light ? light : dark
        let healthy = appearance == .light ? dark : light
        let preferences = UserDefaultsThemePreferenceStore(suiteName: fixture.app)
        preferences.saveSelection(lightID: light.theme.id, darkID: dark.theme.id)
        let before = try fixture.publisher.snapshot()
        let url = try damagedEntry(broken, beside: healthy, in: locations.themes, damage: damage)
        let damaged = try Data(contentsOf: url)
        let startup = fixture.controller { source }
        var ready = 0
        startup.didBecomeReady = { ready += 1 }
        await startup.begin()
        try #require(startup.phase == .ready, "A corrupt catalog entry blocked the whole workspace")
        #expect(ready == 1 && startup.rejectedTheme == nil)
        #expect(startup.takeLaunchRecovery() != nil)
        let controller = ThemeController(preferenceStore: preferences, appearance: appearance)
        let store = try ThemeCatalogStore(directoryURL: locations.themes)
        let state = try await store.reload()
        #expect(controller.applyCustomCatalog(state.catalog))
        #expect(controller.current.id == (appearance == .light ? BundledThemes.light : BundledThemes.dark).id)
        #expect((appearance == .light ? controller.dark : controller.light).id == healthy.theme.id)
        #expect(state.diagnostics.map(\.id) == [broken.stableID])
        #expect(state.diagnostics.first?.problem == .invalidTheme)
        #expect(try Data(contentsOf: url) == damaged)
        #expect(try fixture.publisher.snapshot().digests == before.digests)

        try broken.encoded().write(to: url)
        let repaired = try await store.reload()
        #expect(repaired.diagnostics.isEmpty)
        #expect(controller.applyCustomCatalog(repaired.catalog))
        #expect(controller.current.id == broken.theme.id)
    }

    private func damagedEntry(_ broken: ThemeFile, beside healthy: ThemeFile, in directory: URL,
                              damage: Damage = .translucentBackground) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let url = directory.appendingPathComponent(broken.theme.id + ".json")
        let damaged: Data
        switch damage {
        case .wrongContainer:
            var root = try #require(JSONSerialization.jsonObject(with: broken.encoded()) as? [String: Any])
            root["tokenStyles"] = [Any]()
            damaged = try JSONSerialization.data(withJSONObject: root)
            #expect(throws: ThemeFileError.self) { try ThemeFile.decode(damaged) }
        case .translucentBackground:
            var root = try #require(JSONSerialization.jsonObject(with: broken.encoded()) as? [String: Any])
            var chrome = try #require(root["chrome"] as? [String: Any])
            var background = try #require(chrome["background"] as? [String: Any])
            background["alpha"] = 0.5
            chrome["background"] = background
            root["chrome"] = chrome
            damaged = try JSONSerialization.data(withJSONObject: root)
            #expect(throws: ThemeFileError.invalidField("chrome.background.alpha")) {
                try ThemeFile.decode(damaged)
            }
        case .truncated:
            damaged = try broken.encoded().dropLast()
        }
        try damaged.write(to: url)
        let sibling = directory.appendingPathComponent(healthy.theme.id + ".json")
        try healthy.encoded().write(to: sibling)
        for file in [url, sibling] {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        return url
    }

    private func unsupportedTheme(in directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = directory.appendingPathComponent("harbour.json")
        try Data(#"{"id":"harbour","name":"Harbour"}"#.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return file
    }
}

extension InstallationStartupTests {
    @Test(arguments: ["directory", "capacity"])
    func invalidCatalogDoesNotCreateAnUnusableStage(_ defect: String) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let files = FileManager.default
        let folder = fixture.old.appendingPathComponent("Themes", isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        if defect == "directory" {
            try files.createDirectory(at: folder.appendingPathComponent("folder.json", isDirectory: true),
                                      withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } else {
            let valid = try ThemeFile(theme: BundledThemes.light).encoded()
            for index in 0 ... ThemeCatalogSnapshot.maximumCustomThemes {
                let name = String(format: "00000000-0000-4000-8000-%012x.json", index)
                let file = folder.appendingPathComponent(name)
                try valid.write(to: file)
                try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
        }
        let before = try files.contentsOfDirectory(atPath: folder.path).sorted()
        let source = try InstallationPreferences(application: nil, workspace: nil)
        let controller = fixture.controller { source }
        await controller.begin()
        #expect(controller.phase == .blocked && controller.locations == nil && controller.rejectedTheme == nil)
        #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
        #expect(try files.contentsOfDirectory(atPath: folder.path).sorted() == before)
        let entries = try files.contentsOfDirectory(atPath: fixture.final.path)
        #expect(entries.filter { $0.hasPrefix("installation-stage-") || $0 == "installation-plan.json" }.isEmpty)
    }
}
