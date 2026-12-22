import AppKit
import AppSettings
import FileCore
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import Testing
import Themes
import Workspace

/// A second caller of the unsaved-tabs restore found the launch session already consumed and returned at once, so
/// the delegate went on to open its file while the first restore was still creating windows: two
/// windows for one document.
@MainActor
struct LaunchRestoreSettlingTests {
    @Test func theFileOpenCallbackKeepsOnlyOrderedRegularDocumentURLs() throws {
        #expect(AppDelegate.instancesRespond(to: #selector(NSApplicationDelegate.application(_:open:))))

        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }

        let markdown = root.appendingPathComponent("first #50%.md")
        let alias = root.appendingPathComponent("next.mkdn")
        let link = root.appendingPathComponent("linked.markdown")
        let missing = root.appendingPathComponent("missing.mkd")
        let remote = try #require(URL(string: "https://example.invalid/ignored.md"))
        try Data().write(to: markdown)
        try Data().write(to: alias)
        try files.createSymbolicLink(at: link, withDestinationURL: markdown)

        let accepted = AppDelegate.regularDocumentURLs([remote, link, root, missing, alias])
        #expect(accepted.map(\.path) == [markdown.path, alias.path])
    }

    private func makeCoordinatorWithADirtySession() async throws -> (WindowCoordinator, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("doc.md")
        try "on disk".write(to: file, atomically: true, encoding: .utf8)
        let buffer = RecoveryBuffer(recoveryDirectory: root.appendingPathComponent("Recovery"))
        let sessionStore = WorkspaceSessionStore(fileURL: root.appendingPathComponent("session.json"))
        let dirty = try FileDocument(fileURL: file, recoveryBuffer: buffer).load().updatingText("unsaved")
        let previous = TabStore(sessionStore: sessionStore, recoveryBuffer: buffer)
        previous.newTab(document: dirty)
        #expect(await previous.saveSession())

        let defaults = try #require(UserDefaults(suiteName: "launch-settle-\(UUID().uuidString)"))
        let preferences = FileTreePreferences(store: UserDefaultsFileTreePreferenceStore(defaults: defaults))
        let coordinator = WindowCoordinator(
            sessionStore: sessionStore,
            recoveryBuffer: buffer,
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: AppSettingsModel(store: UserDefaultsAppSettingsStore(defaults: defaults)),
            workspaceStateStore: WorkspaceStateStore(defaults: defaults)
        )
        return (coordinator, root)
    }

    @Test func everyCallerOfTheUnsavedRestoreReturnsOnlyAfterTheWindowsExist() async throws {
        let (coordinator, root) = try await makeCoordinatorWithADirtySession()
        defer {
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }

        let callers = (0 ..< 3).map { _ in
            Task { @MainActor in
                await coordinator.restoreUnsavedSessionTabs()
                return coordinator.controllers.count
            }
        }
        var counts: [Int] = []
        for caller in callers {
            await counts.append(caller.value)
        }

        #expect(counts == [1, 1, 1])
    }

    /// Quit inside the launch grace period built its session from the (still empty) window list and overwrote the
    /// file, so the restore that then ran read an emptied session and the dirty tab, with its recovery, was lost.
    @Test func quittingDuringTheLaunchRestoreKeepsTheDirtyTab() async throws {
        let (coordinator, root) = try await makeCoordinatorWithADirtySession()
        defer {
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }

        coordinator.scheduleSessionRestore { false }
        let result = await coordinator.saveSessionForTermination()

        guard case .saved = result else {
            Issue.record("expected .saved, got \(result)")
            return
        }
        #expect(coordinator.controllers.count == 1)
        let persisted = WorkspaceSessionStore(fileURL: root.appendingPathComponent("session.json")).loadSession()
        #expect(persisted?.tabs.count == 1)
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func aFailedRecoveryReadRetainsTheLaunchSessionForRetry(_ unsavedOnly: Bool) async throws {
        let (coordinator, root) = try await makeCoordinatorWithADirtySession()
        defer {
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }
        let sessionURL = root.appendingPathComponent("session.json")
        let stored = try Data(contentsOf: sessionURL)
        let tab = try #require(coordinator.launchSession?.tabs.first)
        let id = try #require(tab.fileURL?.absoluteString)
        let epoch = try #require(tab.documentRecoveryEpoch)
        let payload = await coordinator.recoveryBuffer.recoveryLocation(for: id, epoch: epoch)
        let bytes = try Data(contentsOf: payload)
        try Data([0xFF]).write(to: payload)
        func restore() async {
            if unsavedOnly {
                await coordinator.restoreUnsavedSessionTabs()
            } else {
                await coordinator.restoreSession()
            }
        }
        await restore()
        #expect(coordinator.controllers.isEmpty)
        #expect(await !coordinator.saveSession())
        #expect(try Data(contentsOf: sessionURL) == stored)
        #expect(coordinator.launchSession?.tabs.first?.id == tab.id)
        try bytes.write(to: payload)
        await restore()
        let current = try #require(coordinator.controllers.first?.model.activeDocument)
        #expect(current.recoveryEpoch == epoch)
        #expect(current.state == .dirty)
        #expect(current.text == "unsaved")
        #expect(coordinator.controllers.count == 1)
        #expect(await coordinator.saveSession())
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func welcomeAfterAnEarlyCommandNeverRestoresADirtyLifetimeTwice(_ cleanFileAlreadyOpen: Bool) async throws {
        let (coordinator, root) = try await makeCoordinatorWithADirtySession()
        defer {
            coordinator.firstRunWindow?.close()
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }
        let clean = root.appendingPathComponent("other.md")
        try Data("other".utf8).write(to: clean)
        let dirty = try #require(coordinator.launchSession?.tabs.first)
        let session = WorkspaceSession(tabs: [dirty, TabRecord(id: UUID(), fileURL: clean)], activeTabID: dirty.id)
        coordinator.launchSession = session
        try #require(coordinator.sessionStore.saveSessionVerified(session))
        coordinator.firstRunWindow = FirstRunWindowController(onStartWriting: {}, onOpenSample: {}, onClose: {})
        await coordinator.settleLaunchRestoration()
        try #require(coordinator.controllers.count == 1)
        let first = try #require(coordinator.controllers.first)
        #expect(first.model.activeDocument?.text == "unsaved")
        if cleanFileAlreadyOpen {
            await coordinator.openDocument(at: clean)
        }
        coordinator.firstRunWindow?.close()
        coordinator.firstRunWindow = nil
        coordinator.scheduleSessionRestore { false }
        await coordinator.awaitLaunchRestore()

        #expect(coordinator.controllers.count == 2)
        #expect(coordinator.controllers.filter { $0.model.tabStore.activeTabID == dirty.id }.count == 1)
        #expect(coordinator.controllers.filter { $0.model.activeDocument?.fileURL == clean.standardizedFileURL }
            .count == 1)
        #expect(coordinator.controllers.contains { $0 === first })
        #expect(first.model.activeDocument?.recoveryEpoch == dirty.documentRecoveryEpoch)
        #expect(await coordinator.saveSession())
    }
}
