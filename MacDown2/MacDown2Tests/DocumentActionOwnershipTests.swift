import AppKit
import EditorCore
import FileTree
import Foundation
@testable import MacDown2
import Testing
import Workspace

@MainActor
@Suite("Document actions retain their source")
struct DocumentActionOwnershipTests {
    @Test func replacingTheFolderAtItsOriginalPathRetiresSearchAndDeferredReveal() async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("note.md")
        try Data("from the chosen folder".utf8).write(to: url)
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        await coordinator.openDocument(at: url, folderRoot: root, folderAccessURL: root)
        let controller = try #require(coordinator.controllerForDocument(url: url))
        await controller.setFileTreeRoot(root)
        let origin = FolderSearchOrigin(
            controller: controller, generation: controller.workspaceRootRequestGeneration,
            lexicalRoot: try #require(controller.fileTreeModel.root),
            accessRoot: try #require(controller.fileTreeModel.rootAccessURL)
        )
        try #require(origin.isCurrent)
        let id = try #require(controller.model.tabStore.activeTabID)
        let system = try #require(controller.editorStore.existingSystem(for: id.uuidString))
        let initial = system.selectedRange
        let target = NSRange(location: 5, length: 3)
        try #require(initial != target)
        coordinator.pendingFolderSearchReveals[id] = PendingFolderSearchReveal(
            generation: coordinator.folderSearchRequestGate.begin(),
            navigationRevision: coordinator.folderSearchNavigationRevision,
            range: target, controllerID: ObjectIdentifier(controller),
            originControllerID: ObjectIdentifier(controller), originGeneration: origin.generation,
            originLexicalRoot: origin.lexicalRoot, originAccessRoot: origin.accessRoot
        )

        // No actor yield. No watcher can invalidate the result for us.
        try FileManager.default.moveItem(at: root, to: parent.appendingPathComponent("moved"))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("other folder".utf8).write(to: url)
        try #require(!controller.fileTreeModel.selectedRootIsCurrent)
        #expect(!origin.isCurrent)
        coordinator.folderSearchEditorLayoutChanged(tabID: id.uuidString)
        #expect(system.selectedRange == initial)
        #expect(system.text == "from the chosen folder")
    }
}
