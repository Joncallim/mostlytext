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
        let origin = try FolderSearchOrigin(
            controller: controller, generation: controller.workspaceRootRequestGeneration,
            lexicalRoot: #require(controller.fileTreeModel.root),
            accessRoot: #require(controller.fileTreeModel.rootAccessURL)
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

extension DocumentActionOwnershipTests {
    private func prepareFolders(in parent: URL) throws -> (URL, URL, URL, URL) {
        let original = parent.appendingPathComponent("A", isDirectory: true)
        let replacement = parent.appendingPathComponent("B", isDirectory: true)
        for directory in [original, replacement] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let first = original.appendingPathComponent("first.md")
        let second = original.appendingPathComponent("second.md")
        try Data("first".utf8).write(to: first)
        try Data("chosen".utf8).write(to: second)
        return (original, replacement, first, second)
    }

    @Test(arguments: ["pending", "loading", "rebuilding", "closed", "created", "stable"])
    func sidebarOpenBelongsToTheWindowAndRootThatChoseIt(_ point: String) async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let (original, replacement, first, second) = try prepareFolders(in: parent)
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        await coordinator.openDocument(at: first, folderRoot: original)
        let owner = try #require(coordinator.controllerForDocument(url: first))
        let model = owner.fileTreeModel
        let context = model.beginOperation()
        var crossedBoundary = false
        let switchRoot: @MainActor () async -> Void = {
            await owner.setFileTreeRoot(replacement)
            crossedBoundary = true
        }
        if point == "loading" || point == "created" {
            coordinator.afterFolderSearchFileLoad = switchRoot
        } else if point == "rebuilding" {
            coordinator.afterFolderSearchRootRebuild = switchRoot
        }
        if point == "created" {
            model.pendingOpenURL = second
        }
        let pending = try #require(coordinator.openTreeItem(
            second, in: model, createdBy: point == "created" ? context : nil
        ))
        if point == "pending" {
            await owner.setFileTreeRoot(replacement)
        }
        if point == "closed" {
            coordinator.removeController(owner)
        }
        await pending.value
        coordinator.afterFolderSearchFileLoad = nil
        coordinator.afterFolderSearchRootRebuild = nil
        #expect(crossedBoundary == ["loading", "created", "rebuilding"].contains(point))
        if point == "stable" {
            let opened = try #require(coordinator.controllerForDocument(url: second))
            #expect(opened.model.activeDocument?.text == "chosen")
            #expect(opened.fileTreeModel.selectedURL == second)
            #expect(opened.fileTreeModel.root == original.standardizedFileURL)
            #expect(opened.fileTreeModel.renamingURL == nil)
        } else {
            #expect(coordinator.controllerForDocument(url: second) == nil)
            #expect(!coordinator.recentFileDocuments.documents.contains(second))
            #expect(model.pendingOpenURL == nil)
        }
        #expect(try Data(contentsOf: second) == Data("chosen".utf8))
    }
}
