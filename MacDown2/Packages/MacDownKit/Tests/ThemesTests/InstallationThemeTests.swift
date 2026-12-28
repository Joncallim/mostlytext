import Foundation
import Testing
@testable import Themes

struct InstallationThemeTests {
    @Test func migrationCapacityCountsOnlyCanonicalManagedNames() throws {
        let limit = ThemeCatalogSnapshot.maximumCustomThemes
        var names = (0 ..< limit).map { String(format: "00000000-0000-4000-8000-%012x.json", $0) }
        names += ["harbour.json", "00000000-0000-4000-8000-000000000ABC.json", "notes.txt"]
        try ThemeCatalogStore.validateInstallationCapacity(names)
        names.append("00000000-0000-4000-8000-000000000abc.json")
        #expect(throws: ThemeCatalogError.catalogFull) {
            try ThemeCatalogStore.validateInstallationCapacity(names)
        }
    }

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

    @Test func onlyDamagedManagedEntriesInAnEstablishedCatalogMayFallBack() throws {
        let fixture = try ThemeDirectoryFixture()
        defer { fixture.cleanup() }
        let id = UUID()
        let url = fixture.url(id)
        for text in [#"{"schemaVersion":1,"#, #"{"schemaVersion":1,"chrome":{}}"#] {
            let bytes = Data(text.utf8)
            try bytes.write(to: url)
            #expect(try rejected(fixture).currentURL == url)
            try ThemeCatalogStore.validateInstallationThemes(in: fixture.root, context: .establishedCatalog)
            #expect(try fixture.bytes(id) == bytes)
        }
        let other = fixture.root.appendingPathComponent("outside.json")
        try Data("{".utf8).write(to: other)
        #expect(throws: RejectedInstallationTheme.self) {
            try ThemeCatalogStore.validateInstallationThemes(in: fixture.root, context: .establishedCatalog)
        }
    }

    @Test func aWrongContainerTypeDoesNotHideTheWorkspaceOrBypassTheDecoder() throws {
        let fixture = try ThemeDirectoryFixture()
        defer { fixture.cleanup() }
        let file = try ThemeFile(theme: BundledThemes.dark)
        var root = try #require(JSONSerialization.jsonObject(with: file.encoded()) as? [String: Any])
        root["tokenStyles"] = [Any]()
        let bytes = try JSONSerialization.data(withJSONObject: root)
        try bytes.write(to: fixture.url(file.stableID))
        #expect(throws: ThemeFileError.invalidField("tokenStyles")) { try ThemeFile.decode(bytes) }
        #expect(try rejected(fixture).currentURL == fixture.url(file.stableID))
        try ThemeCatalogStore.validateInstallationThemes(in: fixture.root, context: .establishedCatalog)
        #expect(try fixture.bytes(file.stableID) == bytes)
    }

    @Test func aBrokenArrayValueRemainsAMalformedEntryRatherThanAMigration() throws {
        let fixture = try ThemeDirectoryFixture()
        defer { fixture.cleanup() }
        let id = UUID()
        let bytes = Data(#"{"schemaVersion":1,"tokenStyles":[keyword]}"#.utf8)
        try bytes.write(to: fixture.url(id))
        #expect(throws: ThemeFileError.invalidJSON) { try ThemeFile.decode(bytes) }
        #expect(try rejected(fixture).currentURL == fixture.url(id))
        try ThemeCatalogStore.validateInstallationThemes(in: fixture.root, context: .establishedCatalog)
        #expect(try fixture.bytes(id) == bytes)
    }

    @Test func wrongContainerTypesStillCheckEachElementBeforeReportingItsShape() {
        let duplicate = Data(#"{"tokenStyles":[{},{"a":1,"\u0061":2}]}"#.utf8)
        let nested = Data(#"{"tokenStyles":[[[[[[[[0]]]]]]]]}"#.utf8)
        #expect(throws: ThemeFileError.duplicateKey("a")) { try ThemeFile.decode(duplicate) }
        #expect(throws: ThemeFileError.excessiveNesting) { try ThemeFile.decode(nested) }
    }

    @Test func anEstablishedCatalogStillRefusesAmbiguousForeignOrUnsafeEntries() throws {
        let fixture = try ThemeDirectoryFixture()
        defer { fixture.cleanup() }
        let url = fixture.url(UUID())
        let broken = [
            "{}", "null", #"{"version":1}"#, #"{"schemaVersion":true}"#, #"{"schemaVersion":"1"}"#,
            #"{"schemaVersion":2,"added":true}"#, #"{"schemaVersion":2,"schemaVersion":1}"#,
            #"{"schemaVersion":1,"schema\u0056ersion":2}"#,
            #"{"schemaVersion":1,"tokenStyles":[{"a":1,"a":2}]}"#,
            #"{"tokenStyles":[],"schemaVersion":2,"schema\u0056ersion":1}"#,
            #"{"schemaVersion":1,"tokenStyles":[[[[[[[[0]]]]]]]]}"#,
            String(repeating: #"{"a":"#, count: 9) + "0" + String(repeating: "}", count: 9),
            String(repeating: " ", count: ThemeFile.maximumFileBytes + 1),
        ]
        for text in broken {
            let bytes = Data(text.utf8)
            try bytes.write(to: url)
            #expect(throws: RejectedInstallationTheme.self) {
                try ThemeCatalogStore.validateInstallationThemes(in: fixture.root, context: .establishedCatalog)
            }
            #expect(try Data(contentsOf: url) == bytes)
        }

        let outside = fixture.base.appendingPathComponent("original")
        try Data("{".utf8).write(to: outside)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: outside)
        #expect(throws: ThemeStorageError.self) {
            try ThemeCatalogStore.validateInstallationThemes(in: fixture.root, context: .establishedCatalog)
        }
        try FileManager.default.removeItem(at: url)
        try FileManager.default.linkItem(at: outside, to: url)
        #expect(throws: ThemeStorageError.unsafeFile) {
            try ThemeCatalogStore.validateInstallationThemes(in: fixture.root, context: .establishedCatalog)
        }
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
