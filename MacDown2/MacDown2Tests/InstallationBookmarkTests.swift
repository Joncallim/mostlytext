import AppSettings
import FileCore
import FileTree
import Foundation
@testable import MacDown2
import Testing
import Workspace

@Suite("Migration bookmark retention and future state admission")
@MainActor
struct InstallationBookmarkTests {
    @Test func independentWindowFixturesDoNotSharePreferences() {
        let first = FileTreePreferences.isolated()
        first.filter.showsHiddenFiles = true
        first.opensOnSingleClick = true
        let second = FileTreePreferences.isolated()
        #expect(!second.filter.showsHiddenFiles)
        #expect(!second.opensOnSingleClick)
    }

    @Test func unresolvedStructuredAndOpaqueBookmarksSurviveLoadingAndRefusal() throws {
        let stored = TestFileTreeStore()
        let lexical = URL(fileURLWithPath: "/private/mostlytext-unavailable-\(UUID().uuidString)")
        let record = try JSONSerialization.data(withJSONObject: [
            "bookmark": Data([0, 1, 2]).base64EncodedString(),
            "lexicalURL": lexical.absoluteString,
        ])
        let opaque = Data([255, 254, 0, 1])
        stored.recentRootBookmarks = [record, opaque]
        stored.recentFileBookmarks = [record, opaque]
        let model = FileTreePreferences(store: stored)
        let folders = RecentFolderRoots(preferences: model, preservesUnavailableBookmarks: true)
        let files = RecentFileDocuments(preferences: model, preservesUnavailableBookmarks: true)
        #expect(folders.roots == [lexical])
        // A missing path cannot distinguish deletion from an unmounted
        // volume. Migration retains the structured record for a chooser.
        #expect(files.unresolvedBookmarkCount == 2)
        #expect(folders.unresolvedBookmarkCount == 1)
        #expect(folders.resolve(lexical) == nil)
        #expect(stored.recentRootBookmarks == [record, opaque])
        #expect(stored.recentFileBookmarks == [record, opaque])
        #expect(files.documents.isEmpty)
        #expect(files.resolve(lexical) == nil)
        files.pruneMissingFiles()
        #expect(stored.recentFileBookmarks == [record, opaque])
        folders.clear(); files.clear()
        #expect(stored.recentRootBookmarks.isEmpty && stored.recentFileBookmarks.isEmpty)
    }

    @Test func futureRecoveryAndPreferenceMembersAreNotSilentlyAdopted() throws {
        #expect(RecoveryBuffer.admitsInstallationLedger(Data("{}".utf8)))
        #expect(!RecoveryBuffer.admitsInstallationLedger(Data("{\"futureOwnership\":true}".utf8)))
        #expect(!RecoveryBuffer.admitsInstallationLedger(Data("{\"retired\":[],\"retired\":[\"x\"]}".utf8)))
        let filter = Data("{\"showsHiddenFiles\":false,\"supportedFilesOnly\":false,\"foldersFirst\":true,\"future\":1}"
            .utf8)
        #expect(!FileTreeInstallationAdmission.admits(["fileTree.filter": filter]))
        let settings = try InstallationPreferences(
            application: ["appSettings.editor": Data("{\"schemaVersion\":999}".utf8)],
            workspace: nil
        )
        #expect(try !UserDefaultsAppSettingsStore.admitsInstallationPreferences(settings.application))
    }

    @Test func outsideBookmarksAreNeverReinterpretedAsOwnedWorkingRoots() throws {
        let opaque = [Data([255, 0, 1])]
        let roots = try RecentFolderRoots.relocatedInstallationBookmarks(opaque, map: { _ in
            Issue.record("An unreadable bookmark cannot authorize a path"); return nil
        })
        let files = try RecentFileDocuments.relocatedInstallationBookmarks(opaque, map: { _ in
            Issue.record("An unreadable bookmark cannot authorize a path"); return nil
        })
        #expect(roots == opaque && files == opaque)
    }
}

extension InstallationBookmarkTests {
    @Test func installationSkipsUnreadableOrDisplacedGrantsBeforeMappingPaths() throws {
        let fixture = try InstallationStartupTests.Fixture()
        defer { fixture.cleanup() }
        let folder = fixture.old.appendingPathComponent("Themes", isDirectory: true)
        let displaced = fixture.root.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: fixture.final, withIntermediateDirectories: false)
        let stored = TestFileTreeStore()
        let preferences = FileTreePreferences(store: stored)
        RecentFolderRoots(preferences: preferences).record(folder)
        let valid = try #require(stored.recentRootBookmarks.first)
        let moved = try RecentFolderRoots.relocatedInstallationBookmarks([valid]) { _ in fixture.final }
        #expect(moved != [valid])
        let invalid = try corruptBookmark(valid)
        try FileManager.default.moveItem(at: folder, to: displaced)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let refused = try RecentFolderRoots.relocatedInstallationBookmarks([valid, invalid]) { _ in
            Issue.record("A folder label no longer identifies the recorded folder")
            return fixture.final
        }
        #expect(refused == [valid, invalid])
        let file = folder.appendingPathComponent("note.md")
        try Data("current file".utf8).write(to: file)
        RecentFileDocuments(preferences: preferences).record(file)
        let recorded = try #require(stored.recentFileBookmarks.first)
        let damaged = try corruptBookmark(recorded)
        let retained = try RecentFileDocuments.relocatedInstallationBookmarks([damaged]) { _ in
            Issue.record("An unreadable grant must not be replaced from the file name")
            return file
        }
        #expect(retained == [damaged])
    }

    private func corruptBookmark(_ data: Data) throws -> Data {
        var row = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        row["bookmark"] = Data([0, 1, 2]).base64EncodedString()
        return try JSONSerialization.data(withJSONObject: row)
    }
}

extension InstallationStartupTests {
    @Test func aManagedAliasDoesNotReplaceAnUnresolvedOrDifferentFolderGrant() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let folder = fixture.old.appendingPathComponent("Themes", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let valid = try folder.bookmarkData(options: .withSecurityScope)
        let displaced = fixture.root.appendingPathComponent("Moved", isDirectory: true)
        try FileManager.default.moveItem(at: folder, to: displaced)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let grants: [Data?] = [valid, Data([0, 1, 2]), nil]
        let records = grants.map { TabRecord(id: UUID(), folderRootBookmark: $0, folderRootAlias: folder) }
        let session = WorkspaceSession(tabs: records)
        let sourceSession = WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
        try #require(sourceSession.saveSessionVerified(session))
        let state = try InstallationPreferences(application: nil, workspace: nil)
        let controller = fixture.controller { state }
        await controller.begin()
        try #require(controller.phase == .ready)
        let locations = try #require(controller.locations)
        let migrated = try #require(WorkspaceSessionStore(fileURL: locations.session).loadSession())
        #expect(migrated.tabs.map(\.id) == records.map(\.id))
        #expect(migrated.tabs.map(\.folderRootAlias) == records.map(\.folderRootAlias))
        #expect(migrated.tabs.map(\.folderRootBookmark) == grants)
        #expect(sourceSession.loadSession()?.tabs.map(\.folderRootBookmark) == grants)
    }
}

extension InstallationBookmarkTests {
    @Test func staleGrantCannotFollowAnotherFolderAtTheSameName() throws {
        let fixture = try InstallationStartupTests.Fixture()
        defer { fixture.cleanup() }
        let grants = TestFileTreeStore()
        let prefs = FileTreePreferences(store: grants)
        let first = fixture.old.appendingPathComponent("selected", isDirectory: true)
        let moved = fixture.old.appendingPathComponent("original", isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: first, withIntermediateDirectories: false)
        let identity = try #require(FileTreeRootIdentity(url: first))
        let live = RecentFolderRoots(preferences: prefs, preservesUnavailableBookmarks: true)
        live.record(first)
        let saved = grants.recentRootBookmarks
        try #require(saved.count == 1)
        try files.moveItem(at: first, to: moved)
        try files.createDirectory(at: first, withIntermediateDirectories: false)
        try #require(FileTreeRootIdentity(url: first) != identity)
        #expect(live.resolve(first) == nil)
        #expect(grants.recentRootBookmarks == saved)
        let restarted = RecentFolderRoots(preferences: prefs, preservesUnavailableBookmarks: true)
        #expect(restarted.roots == [first.standardizedFileURL])
        let entry = try #require(restarted.roots.first)
        #expect(restarted.resolve(entry) == nil)
        #expect(grants.recentRootBookmarks == saved)
        try files.removeItem(at: first)
        let persisted = try #require(try JSONSerialization.jsonObject(with: saved[0]) as? [String: Any])
        let encoded = try #require(persisted["bookmark"] as? String)
        let bookmark = try #require(Data(base64Encoded: encoded))
        var stale = false
        let resolved = FolderBookmark.resolve(bookmark, stale: &stale)
        #expect(resolved.flatMap { FileTreeRootIdentity(url: $0) } == identity)
        let selected = try #require(restarted.resolve(entry))
        #expect(FileTreeRootIdentity(url: selected.accessURL) == identity)
    }
}
