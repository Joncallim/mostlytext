import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    @Test(arguments: [false, true], [0, 1, 2])
    func unavailableFolderSurvivesPublicationWithoutAuthorizingItsAlias(
        hasAlias: Bool, scenario: Int
    ) async throws {
        let files = FileManager.default
        let parent = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: parent) }
        let alias = parent.appendingPathComponent("not-authorized", isDirectory: true)
        try files.createDirectory(at: alias, withIntermediateDirectories: true)
        let file = parent.appendingPathComponent("notes.md")
        let bytes = Data("hello\r\n日本語".utf8)
        try bytes.write(to: file)
        let duringSave = scenario == 1
        let opaque = try unavailableGrant(alias, moved: scenario == 2)
        let record = TabRecord(id: UUID(), fileURL: file, folderRootBookmark: opaque,
                               folderRootAlias: hasAlias ? alias : nil)
        let store = MemorySessionStore()
        store.session = WorkspaceSession(tabs: [record], activeTabID: record.id)
        let buffer = RecoveryBuffer(recoveryDirectory: parent.appendingPathComponent("Recovery"))
        let owner = makeCoordinator(sessions: store, recovery: buffer)
        let restoring = TabStore(sessionStore: store, recoveryBuffer: buffer)
        await restoring.restoreSessionIfNeeded()
        let tab = try #require(restoring.tabs.first)
        let controller = owner.makeRestoredController(tab: tab)
        owner.controllers = [controller]
        defer { controller.window?.close() }
        owner.applyRestoredState(controller: controller, tab: tab)
        #expect(controller.model.folderURL == nil)
        #expect(controller.fileTreeModel.root == nil)
        try #require(await owner.saveSessionResult().persisted)
        let saved = try #require(store.session?.tabs.first)
        #expect(saved.folderRootBookmark == opaque)
        #expect(saved.folderRootAlias == record.folderRootAlias)
        #expect(controller.fileTreeModel.selectedRootIdentity == nil)
        #expect(controller.sessionFolderBookmark(for: UUID()) == nil)
        #expect(try Data(contentsOf: file) == bytes)

        if hasAlias {
            let replacement = parent.appendingPathComponent("selected", isDirectory: true)
            try files.createDirectory(at: replacement, withIntermediateDirectories: true)
            await changeFolder(to: replacement, on: controller, coordinator: owner, duringSave: duringSave)
            try #require(await owner.saveSessionResult().persisted)
            let chosen = try #require(store.session?.tabs.first)
            #expect(chosen.folderRootAlias == replacement.standardizedFileURL)
            #expect(chosen.folderRootBookmark != nil && chosen.folderRootBookmark != opaque)
        }
        await changeFolder(to: nil, on: controller, coordinator: owner, duringSave: duringSave)
        try #require(await owner.saveSessionForTermination().persisted)
        let cleared = try #require(store.session?.tabs.first)
        #expect(cleared.folderRootAlias == nil && cleared.folderRootBookmark == nil)
    }

    private func unavailableGrant(_ alias: URL, moved: Bool) throws -> Data {
        guard moved else { return Data("unresolvable".utf8) }
        let data = try alias.bookmarkData(options: .withSecurityScope)
        let target = alias.deletingLastPathComponent().appendingPathComponent("moved", isDirectory: true)
        try FileManager.default.moveItem(at: alias, to: target)
        try FileManager.default.createDirectory(at: alias, withIntermediateDirectories: false)
        return data
    }

    private func changeFolder(to url: URL?, on controller: WindowController, coordinator: WindowCoordinator,
                              duringSave: Bool) async {
        let change: @MainActor () async -> Void = {
            controller.model.setFolderRoot(url)
            await controller.enqueueFileTreeRoot(url).value
        }
        if duringSave {
            coordinator.afterSessionRecoveryPersisted = {
                coordinator.afterSessionRecoveryPersisted = nil
                await change()
            }
        } else {
            await change()
        }
    }
}
