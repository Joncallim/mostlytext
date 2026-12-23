import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    @Test(arguments: [false, true])
    func unavailableFolderSurvivesPublicationWithoutAuthorizingItsAlias(hasAlias: Bool) async throws {
        let files = FileManager.default
        let parent = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: parent) }
        let alias = parent.appendingPathComponent("not-authorized", isDirectory: true)
        try files.createDirectory(at: alias, withIntermediateDirectories: true)
        let file = parent.appendingPathComponent("notes.md")
        let bytes = Data("hello\r\n日本語".utf8)
        try bytes.write(to: file)
        let opaque = Data("unresolvable".utf8)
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
            controller.model.setFolderRoot(replacement)
            await controller.enqueueFileTreeRoot(replacement).value
            try #require(await owner.saveSessionResult().persisted)
            let chosen = try #require(store.session?.tabs.first)
            #expect(chosen.folderRootAlias == replacement.standardizedFileURL)
            #expect(chosen.folderRootBookmark != nil && chosen.folderRootBookmark != opaque)
        }
        controller.model.setFolderRoot(nil)
        await controller.enqueueFileTreeRoot(nil).value
        try #require(await owner.saveSessionForTermination().persisted)
        let cleared = try #require(store.session?.tabs.first)
        #expect(cleared.folderRootAlias == nil && cleared.folderRootBookmark == nil)
    }
}
