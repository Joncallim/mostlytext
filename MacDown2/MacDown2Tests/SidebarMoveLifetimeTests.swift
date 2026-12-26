import AppKit
import FileCore
import FileTree
import Foundation
@testable import MacDown2
import Testing
import Workspace

@MainActor
@Suite("A delayed sidebar move still belongs to its original document", .serialized)
struct SidebarMoveLifetimeTests {
    private let draft = "edited 👩🏽‍💻\r\ncafe\u{301}\n"

    private func window(
        _ coordinator: WindowCoordinator, document url: URL, folder: URL
    ) async throws -> WindowController {
        let model = coordinator.makeWindowModel()
        let opened = try await FileDocument.create(fileURL: url, recoveryBuffer: coordinator.recoveryBuffer).load()
        model.tabStore.newTab(document: opened)
        model.setFolderRoot(folder)
        let owner = coordinator.makeWindowController(model: model)
        coordinator.controllers.append(owner)
        var bound = false
        owner.externalFileController.afterObservationContextHandled = { _ in bound = true }
        defer { owner.externalFileController.afterObservationContextHandled = nil }
        await owner.setFileTreeRoot(folder)
        await owner.externalFileController.bindTask?.value
        try await ExternalSourceFidelityTests().waitUntil("initial document observation") { bound }
        try #require(owner.model.tabStore.tabs.count == 1)
        try #require(owner.model.activeDocument?.fileURL == url)
        try #require(await coordinator.saveSessionResult().persisted)
        return owner
    }

    private func verifySession(_ coordinator: WindowCoordinator, file: URL, epoch: UUID) async throws {
        let result = await coordinator.saveSessionResult()
        try #require(result.persisted)
        let session = try #require(coordinator.sessionStore.loadSession())
        let saved = try #require(session.tabs.first { $0.fileURL == file })
        #expect(saved.fileURL == file)
        #expect(saved.documentRecoveryEpoch == epoch)
        let buffer = try await coordinator.recoveryBuffer.load(for: file.absoluteString, epoch: epoch)
        #expect(buffer?.isExactlyEqual(to: draft) == true)
    }

    @Test(arguments: [true, false])
    func reusedSourceDoesNotAdoptANewDraftOrItsFolder(directory: Bool) async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["old/A.md": "original"])
        defer { coordinator.controllers.forEach { $0.close() } }
        let oldFolder = tree.root.appendingPathComponent("old", isDirectory: true)
        let file = oldFolder.appendingPathComponent("A.md")
        let source = directory ? oldFolder : file
        let destination = directory ? tree.root.appendingPathComponent("new", isDirectory: true)
            : oldFolder.appendingPathComponent("B.md")
        let movedFile = directory ? destination.appendingPathComponent("A.md") : destination
        let move = try SidebarMove(from: source, coordinator: coordinator)
        try FileManager.default.moveItem(at: source, to: destination)
        try FileManager.default.createDirectory(at: oldFolder, withIntermediateDirectories: true)
        try Data("new owner".utf8).write(to: file)
        let owner = try await window(coordinator, document: file, folder: oldFolder)
        coordinator.recentFolderRoots.record(oldFolder)
        owner.model.tabStore.updateActiveDocument { $0.updatingText(draft) }
        let before = try #require(owner.model.activeDocument)
        try await move.perform { FileTreeOperationResult(url: destination, isCurrent: true) }
        let after = try #require(owner.model.activeDocument)
        #expect(after.fileURL == file)
        #expect(after.recoveryEpoch == before.recoveryEpoch)
        #expect(after.text.isExactlyEqual(to: draft) && after.state == .dirty)
        #expect(owner.model.folderURL == oldFolder)
        #expect(owner.fileTreeModel.root == oldFolder)
        #expect(coordinator.recentFolderRoots.roots.first == oldFolder)
        #expect(try Data(contentsOf: movedFile) == Data("original".utf8))
        #expect(try Data(contentsOf: file) == Data("new owner".utf8))
        try await verifySession(coordinator, file: file, epoch: before.recoveryEpoch)
    }

    @Test(arguments: ["rename", "case", "folder"])
    func liveDraftFollowsItsMovedFileOrParent(_ direction: String) async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["old/A.md": "baseline"])
        defer { coordinator.controllers.forEach { $0.close() } }
        let folder = tree.root.appendingPathComponent("old", isDirectory: true)
        let file = folder.appendingPathComponent("A.md")
        let owner = try await window(coordinator, document: file, folder: folder)
        coordinator.recentFolderRoots.record(folder)
        try #require(await owner.fileTreeModel.reveal(file))
        let start = try #require(owner.model.activeDocument)
        let directory = direction == "folder"
        let source = directory ? folder : file
        let target = directory ? tree.root.appendingPathComponent("new", isDirectory: true)
            : folder.appendingPathComponent(direction == "case" ? "a.md" : "B.md")
        let newFile = directory ? target.appendingPathComponent("A.md") : target
        let move = try SidebarMove(from: source, coordinator: coordinator)
        try FileManager.default.moveItem(at: source, to: target)
        owner.model.tabStore.updateActiveDocument { $0.updatingText(draft) }
        try await move.perform { FileTreeOperationResult(url: target, isCurrent: true) }
        let after = try #require(owner.model.activeDocument)
        #expect(after.fileURL == newFile)
        #expect(after.recoveryEpoch != start.recoveryEpoch)
        #expect(after.text.isExactlyEqual(to: draft) && after.state == .dirty)
        let newRoot = directory ? target : folder
        #expect(owner.model.folderURL == newRoot)
        #expect(owner.fileTreeModel.root == newRoot)
        #expect(owner.fileTreeModel.selectedRootIsCurrent)
        if directory {
            #expect(owner.folderSearchModel.root == newRoot)
            #expect(owner.fileTreeModel.selectedURL == newFile)
            #expect(owner.fileTreeModel.rows.contains { $0.entry.url == newFile })
        }
        #expect(coordinator.recentFolderRoots.roots.first == newRoot)
        #expect(try Data(contentsOf: newFile) == Data("baseline".utf8))
        try await verifySession(coordinator, file: newFile, epoch: after.recoveryEpoch)
    }

    @Test func interruptedMoveChecksTheSourceAgainWithoutApplyingTheIntermediateNotice() async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["document.md": "baseline"])
        defer { coordinator.controllers.forEach { $0.close() } }
        let file = tree.root.appendingPathComponent("document.md")
        let owner = try await window(coordinator, document: file, folder: tree.root)
        let source = try #require(owner.model.activeDocument)
        let controller = owner.externalFileController
        let move = try SidebarMove(from: file, coordinator: coordinator)
        var delivered = false
        var refreshed = false
        controller.afterObservationContextHandled = { context in
            if case .missing = context.observation {
                delivered = true
            } else if case .available = context.observation, delivered {
                refreshed = true
            }
        }
        defer { controller.afterObservationContextHandled = nil }
        do {
            try await move.perform {
                let request = await controller.monitor.currentRequestGeneration()
                controller.handle(DocumentFileObservationContext(
                    observation: .missing(file), bindingGeneration: controller.lifecycleGeneration,
                    requestGeneration: request, expectedURL: file
                ))
                try await ExternalSourceFidelityTests().waitUntil("old binding notification") { delivered }
                #expect(owner.model.activeDocument?.mutationGeneration == source.mutationGeneration)
                #expect(owner.model.activeDocument?.backingState == .available)
                throw FileTreeOperationError.staleOperation
            }
            Issue.record("The interrupted file operation should surface its error")
        } catch FileTreeOperationError.staleOperation {}
        try await ExternalSourceFidelityTests().waitUntil("fresh probe after failed move") { refreshed }
        #expect(owner.model.activeDocument?.recoveryEpoch == source.recoveryEpoch)
        #expect(owner.model.activeDocument?.backingState == .available)
        #expect(owner.model.activeDocument?.text == "baseline")
    }

    @Test func newRootChoiceAtTheSameNameKeepsItsOwnSelection() async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["old/A.md": "original"])
        defer { coordinator.controllers.forEach { $0.close() } }
        let root = tree.root.appendingPathComponent("old", isDirectory: true)
        let moved = tree.root.appendingPathComponent("moved", isDirectory: true)
        let source = root.appendingPathComponent("A.md")
        let owner = try await window(coordinator, document: source, folder: root)
        coordinator.recentFolderRoots.record(root)
        let move = try SidebarMove(from: root, coordinator: coordinator)
        try FileManager.default.moveItem(at: root, to: moved)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let other = root.appendingPathComponent("other.md")
        try Data("new folder".utf8).write(to: other)
        await owner.setFileTreeRoot(root)
        coordinator.recentFolderRoots.record(root)
        try #require(await owner.fileTreeModel.reveal(other))
        try await move.perform { FileTreeOperationResult(url: moved, isCurrent: true) }
        #expect(owner.model.activeDocument?.fileURL == moved.appendingPathComponent("A.md"))
        #expect(owner.model.folderURL == root)
        #expect(owner.fileTreeModel.root == root)
        #expect(owner.fileTreeModel.selectedRootIsCurrent)
        #expect(owner.fileTreeModel.selectedURL == other)
        #expect(owner.folderSearchModel.root == root)
        #expect(coordinator.recentFolderRoots.roots.first == root)
    }

    @Test func replacementAtTheDestinationDoesNotInheritTheDraft() async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["A.md": "baseline"])
        defer { coordinator.controllers.forEach { $0.close() } }
        let source = tree.root.appendingPathComponent("A.md")
        let target = tree.root.appendingPathComponent("B.md")
        let owner = try await window(coordinator, document: source, folder: tree.root)
        let move = try SidebarMove(from: source, coordinator: coordinator)
        owner.model.tabStore.updateActiveDocument { $0.updatingText(draft) }
        let original = try #require(owner.model.activeDocument)
        try FileManager.default.moveItem(at: source, to: target)
        try Data("other".utf8).write(to: target, options: .atomic)
        try await move.perform { FileTreeOperationResult(url: target, isCurrent: true) }
        #expect(owner.model.activeDocument?.recoveryEpoch == original.recoveryEpoch)
        #expect(owner.model.activeDocument?.fileURL == source)
        #expect(owner.model.activeDocument?.text.isExactlyEqual(to: draft) == true)
        #expect(try Data(contentsOf: target) == Data("other".utf8))
        try await verifySession(coordinator, file: source, epoch: original.recoveryEpoch)
    }

    @Test(arguments: [true, false])
    func destinationOpenedBeforeDeliveryKeepsBothDrafts(dirty: Bool) async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["A.md": "baseline"])
        defer { coordinator.controllers.forEach { $0.close() } }
        let file = tree.root.appendingPathComponent("A.md")
        let target = tree.root.appendingPathComponent("B.md")
        let first = try await window(coordinator, document: file, folder: tree.root)
        // Hold the independent Finder move path. This test delivers only
        // the sidebar completion after the destination has its own owner.
        first.externalFileController.dispose()
        if dirty {
            first.model.tabStore.updateActiveDocument { $0.updatingText(draft) }
        }
        let source = try #require(first.model.activeDocument)
        let move = try SidebarMove(from: file, coordinator: coordinator)
        try FileManager.default.moveItem(at: file, to: target)
        let second = try await window(coordinator, document: target, folder: tree.root)
        second.model.tabStore.updateActiveDocument { $0.updatingText("different draft") }
        let destination = try #require(second.model.activeDocument)
        try #require(first.model.activeDocument?.fileURL == file)
        try #require(await coordinator.saveSessionResult().persisted)
        try await move.perform { FileTreeOperationResult(url: target, isCurrent: true) }
        #expect(coordinator.controllerForDocument(url: target) === second)
        #expect(first.model.activeDocument?.fileURL == file)
        #expect(first.model.activeDocument?.recoveryEpoch == source.recoveryEpoch)
        #expect(second.model.activeDocument?.fileURL == target)
        #expect(second.model.activeDocument?.recoveryEpoch == destination.recoveryEpoch)
        #expect(try Data(contentsOf: target) == Data("baseline".utf8))
        if dirty {
            try await verifySession(coordinator, file: file, epoch: source.recoveryEpoch)
        } else {
            #expect(first.model.activeDocument?.text == "baseline")
            #expect(first.model.activeDocument?.state == .clean)
        }
        let other = try await coordinator.recoveryBuffer.load(for: destination.id, epoch: destination.recoveryEpoch)
        #expect(other == "different draft")
    }
}

extension SidebarMoveLifetimeTests {
    @Test(arguments: [false, true])
    func quitDuringRefreshCannotForgetTheMovedDocumentOrFolder(folderOnly: Bool) async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["old/A.md": "baseline", "other.md": "other"])
        defer { coordinator.controllers.forEach { $0.close() } }
        let folder = tree.root.appendingPathComponent("old", isDirectory: true)
        let file = folderOnly ? tree.root.appendingPathComponent("other.md") : folder.appendingPathComponent("A.md")
        let from = folderOnly ? folder : file
        let destination = folderOnly ? tree.root.appendingPathComponent("new", isDirectory: true)
            : folder.appendingPathComponent("B.md")
        let owner = try await window(coordinator, document: file, folder: folder)
        let store = try #require(coordinator.sessionStore as? SessionViewStateRoundTripTests.MemorySessionStore)
        let first = try #require(store.session?.tabs.first)
        try #require(first.fileURL == file && first.folderRootBookmark != nil)
        let move = try SidebarMove(from: from, coordinator: coordinator)
        try await move.perform {
            try FileManager.default.moveItem(at: from, to: destination)
            let before = store.publicationCount
            let result = await coordinator.saveSessionForTermination()
            #expect(!result.persisted)
            #expect(store.publicationCount == before)
            if result.persisted {
                let reopened = TabStore(sessionStore: store, recoveryBuffer: coordinator.recoveryBuffer)
                await reopened.restoreSessionIfNeeded()
                #expect(reopened.tabs.first?.document.fileURL == (folderOnly ? file : destination))
                #expect(reopened.tabs.first?.folderRootBookmark != nil)
            }
            return FileTreeOperationResult(url: destination, isCurrent: true)
        }

        let document = folderOnly ? file : destination
        let root = folderOnly ? destination : folder
        #expect(owner.model.activeDocument?.fileURL == document)
        #expect(owner.model.folderURL == root)
        try #require(await coordinator.saveSessionForTermination().persisted)
        let restored = TabStore(sessionStore: store, recoveryBuffer: coordinator.recoveryBuffer)
        await restored.restoreSessionIfNeeded()
        let tab = try #require(restored.tabs.first)
        #expect(tab.document.fileURL == document)
        #expect(tab.document.text == (folderOnly ? "other" : "baseline"))
        #expect(tab.folderRootAlias == root)
        var stale = false
        let data = try #require(tab.folderRootBookmark)
        let resolved = try #require(FolderBookmark.resolve(data, stale: &stale))
        #expect(FileTreeRootIdentity(url: resolved) == FileTreeRootIdentity(url: root))
        #expect(try Data(contentsOf: folderOnly ? destination.appendingPathComponent("A.md") : destination) ==
            Data("baseline".utf8))
    }

    @Test func quitRechecksTheMoveAtCommitAndAllowsRetryAfterFailure() async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["A.md": "original"])
        defer { coordinator.controllers.forEach { $0.close() } }
        let file = tree.root.appendingPathComponent("A.md")
        let owner = try await window(coordinator, document: file, folder: tree.root)
        let store = try #require(coordinator.sessionStore as? SessionViewStateRoundTripTests.MemorySessionStore)
        let before = store.publicationCount
        var release: (@MainActor () -> Void)?
        coordinator.afterSessionRecoveryPersisted = {
            coordinator.afterSessionRecoveryPersisted = nil
            release = coordinator.documentHandoffs.beginMove(from: file)
        }
        let quit = await coordinator.saveSessionForTermination()
        #expect(!quit.persisted)
        #expect(store.publicationCount == before)
        try #require(release != nil)
        release?()

        let move = try SidebarMove(from: file, coordinator: coordinator)
        do {
            try await move.perform {
                #expect(await coordinator.saveSessionResult(allowingSaveAsPublicationFor: owner.model).persisted)
                #expect(await coordinator.saveSessionResult().persisted)
                throw FileTreeOperationError.staleOperation
            }
            Issue.record("A refused operation must report the failure")
        } catch FileTreeOperationError.staleOperation {}
        #expect(await coordinator.saveSessionForTermination().persisted)
        #expect(store.session?.tabs.first?.fileURL == file)
        #expect(try Data(contentsOf: file) == Data("original".utf8))
    }
}
