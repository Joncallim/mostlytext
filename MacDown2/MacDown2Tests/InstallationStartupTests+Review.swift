import AppKit
import AppSettings
import Foundation
@testable import MacDown2
import Testing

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
        await controller.begin()
        #expect(controller.phase == .blocked && controller.canQuitWithoutSession)
        #expect(controller.rejectedTheme == nil && controller.locations == nil)
        #expect(controller.reviewDirectory == nil)
        #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
        #expect(try Data(contentsOf: file) == bytes)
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

    private func unsupportedTheme(in directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = directory.appendingPathComponent("harbour.json")
        try Data(#"{"id":"harbour","name":"Harbour"}"#.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return file
    }
}
