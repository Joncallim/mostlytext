import Foundation
import Testing
@testable import Themes

struct InstallationThemeTests {
    @Test func oversizedFileCanBeIdentifiedWithoutAcceptingChangedBytes() throws {
        let fixture = try ThemeDirectoryFixture()
        defer { fixture.cleanup() }
        let url = fixture.root.appendingPathComponent("old.json")
        let bytes = Data(repeating: 0x41, count: ThemeFile.maximumFileBytes + 1)
        try bytes.write(to: url)
        let failure = try rejected(fixture)
        #expect(failure.currentURL == url)
        #expect(try Data(contentsOf: url) == bytes)
        try Data("{}".utf8).write(to: url)
        #expect(failure.currentURL == nil)
    }

    @Test func replacingTheCatalogInvalidatesAnOutstandingReview() throws {
        let fixture = try ThemeDirectoryFixture()
        defer { fixture.cleanup() }
        let url = fixture.root.appendingPathComponent("old.json")
        try Data("{}".utf8).write(to: url)
        let failure = try rejected(fixture)
        #expect(failure.currentURL == url)
        let folder = fixture.base.appendingPathComponent("previous")
        try FileManager.default.moveItem(at: fixture.root, to: folder)
        try ThemeCatalogStore.validateInstallationThemes(in: fixture.root)
        #expect(!FileManager.default.fileExists(atPath: fixture.root.path))
        #expect(failure.currentURL == nil)
        try FileManager.default.createSymbolicLink(at: fixture.root, withDestinationURL: folder)
        #expect(failure.currentURL == nil)
        #expect(throws: ThemeStorageError.invalidDirectory) {
            try ThemeCatalogStore.validateInstallationThemes(in: fixture.root)
        }
    }

    @Test func compatibleFilesRemainUnchangedAndHardLinksAreNeverOfferedForReview() throws {
        let fixture = try ThemeDirectoryFixture()
        defer { fixture.cleanup() }
        let file = try ThemeFile(theme: BundledThemes.light)
        try fixture.put(file)
        try ThemeCatalogStore.validateInstallationThemes(in: fixture.root)
        #expect(try fixture.bytes(file.stableID) == file.encoded())
        let other = fixture.base.appendingPathComponent("copy.json")
        try FileManager.default.linkItem(at: fixture.url(file.stableID), to: other)
        #expect(throws: ThemeStorageError.unsafeFile) {
            try ThemeCatalogStore.validateInstallationThemes(in: fixture.root)
        }
        #expect(try Data(contentsOf: other) == file.encoded())
    }

    private func rejected(_ fixture: ThemeDirectoryFixture) throws -> RejectedInstallationTheme {
        do {
            try ThemeCatalogStore.validateInstallationThemes(in: fixture.root)
        } catch let failure as RejectedInstallationTheme {
            return failure
        }
        throw ThemeStorageError.unsafeFile
    }
}
