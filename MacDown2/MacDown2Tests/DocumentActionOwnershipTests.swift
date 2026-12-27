import AppKit
import EditorCore
import FileCore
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
        // Opening the document already installed this folder. A second
        // request can be superseded by the window's activation refresh.
        try #require(controller.workspaceRootRequestGeneration == 1)
        try #require(controller.workspaceTreeRootAppliedGeneration == controller.workspaceRootRequestGeneration)
        try #require(controller.folderSearchModel.root == root.standardizedFileURL)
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
    private struct Folders {
        let original: URL
        let replacement: URL
        let first: URL
        let second: URL
    }

    private func prepareFolders(in parent: URL) throws -> Folders {
        let original = parent.appendingPathComponent("A", isDirectory: true)
        let replacement = parent.appendingPathComponent("B", isDirectory: true)
        for directory in [original, replacement] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let first = original.appendingPathComponent("first.md")
        let second = original.appendingPathComponent("second.md")
        try Data("first".utf8).write(to: first)
        try Data("chosen".utf8).write(to: second)
        return Folders(original: original, replacement: replacement, first: first, second: second)
    }

    @Test(arguments: ["pending", "loading", "rebuilding", "closed", "created", "stable"])
    func sidebarOpenBelongsToTheWindowAndRootThatChoseIt(_ point: String) async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let files = try prepareFolders(in: parent)
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        await coordinator.openDocument(at: files.first, folderRoot: files.original)
        let owner = try #require(coordinator.controllerForDocument(url: files.first))
        let model = owner.fileTreeModel
        let context = model.beginOperation()
        var crossedBoundary = false
        let switchRoot: @MainActor () async -> Void = {
            await owner.setFileTreeRoot(files.replacement)
            crossedBoundary = true
        }
        if point == "loading" || point == "created" {
            coordinator.afterFolderSearchFileLoad = switchRoot
        } else if point == "rebuilding" {
            coordinator.afterFolderSearchRootRebuild = switchRoot
        }
        if point == "created" {
            model.pendingOpenURL = files.second
        }
        let pending = try #require(coordinator.openTreeItem(
            files.second, in: model, createdBy: point == "created" ? context : nil
        ))
        if point == "pending" {
            await owner.setFileTreeRoot(files.replacement)
        }
        if point == "closed" {
            coordinator.removeController(owner)
            owner.close()
        }
        await pending.value
        coordinator.afterFolderSearchFileLoad = nil
        coordinator.afterFolderSearchRootRebuild = nil
        #expect(crossedBoundary == ["loading", "created", "rebuilding"].contains(point))
        if point == "stable" {
            let opened = try #require(coordinator.controllerForDocument(url: files.second))
            #expect(opened.model.activeDocument?.text == "chosen")
            #expect(opened.fileTreeModel.selectedURL == files.second)
            #expect(opened.fileTreeModel.root == files.original.standardizedFileURL)
            #expect(opened.fileTreeModel.renamingURL == nil)
        } else {
            #expect(coordinator.controllerForDocument(url: files.second) == nil)
            #expect(!coordinator.recentFileDocuments.documents.contains(files.second))
            #expect(model.pendingOpenURL == nil)
        }
        #expect(try Data(contentsOf: files.second) == Data("chosen".utf8))
    }

    @Test func quickOpenCarriesTheChosenRowToTheDestinationTab() async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let files = try prepareFolders(in: parent)
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        await coordinator.openDocument(at: files.first, folderRoot: files.original)
        let owner = try #require(coordinator.controllerForDocument(url: files.first))
        let window = try #require(owner.window)
        let origin = try #require(owner.currentQuickOpenOrigin)
        let gate = QuickOpenActionGate(index: owner.workspaceFileIndex) { owner.currentQuickOpenOrigin }
        try await coordinator.openQuickOpenItem(
            #require(WorkspaceFileSelection(files.second)), origin: origin, controller: owner,
            window: window, gate: gate
        )
        let opened = try #require(coordinator.controllerForDocument(url: files.second))
        #expect(opened.fileTreeModel.selectedURL == files.second)
        #expect(opened.fileTreeModel.root == origin.lexicalRoot)
        #expect(opened.fileTreeModel.rootAccessURL == origin.accessRoot)
    }

    @Test func changingTheAccessPathAloneRetiresTheSelectedFolder() async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let files = try prepareFolders(in: parent)
        let alias = parent.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: files.original)
        let fixture = try TextFilterCoordinatorTests.makeController()
        defer { fixture.controller.close() }
        await fixture.controller.setFileTreeRoot(alias, accessURL: files.original)
        let model = fixture.controller.fileTreeModel
        try #require(model.selectedRootIsCurrent)
        let moved = parent.appendingPathComponent("moved")
        try FileManager.default.moveItem(at: files.original, to: moved)
        try FileManager.default.removeItem(at: alias)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: moved)
        try FileManager.default.createDirectory(at: files.original, withIntermediateDirectories: true)
        #expect(!model.selectedRootIsCurrent)
        #expect(fixture.controller.currentQuickOpenOrigin == nil)
    }
}

extension DocumentActionOwnershipTests {
    @Test(arguments: [false, true])
    func queuedRootMustStillBeTheSelectedDirectory(_ alias: Bool) async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let files = try prepareFolders(in: parent)
        let fixture = try TextFilterCoordinatorTests.makeController()
        let owner = fixture.controller
        defer { owner.close() }
        let root = alias ? parent.appendingPathComponent("alias") : files.original
        if alias {
            try FileManager.default.createSymbolicLink(at: root, withDestinationURL: files.original)
        }
        owner.model.setFolderRoot(root)
        let operation = owner.enqueueFileTreeRoot(root, accessURL: files.original)
        if alias {
            try FileManager.default.removeItem(at: root)
            try FileManager.default.createSymbolicLink(at: root, withDestinationURL: files.replacement)
        } else {
            try FileManager.default.moveItem(at: root, to: parent.appendingPathComponent("held"))
            try FileManager.default.moveItem(at: files.replacement, to: root)
        }
        await operation.value
        #expect(owner.currentQuickOpenOrigin == nil)
        #expect(owner.folderSearchModel.root == nil)
        #expect(owner.fileTreeModel.rows.isEmpty)
        #expect(owner.fileTreeModel.root == nil)
        #expect(owner.model.folderURL == nil)
    }

    @Test func unrelatedDirectoriesCannotFormOneFolder() async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let files = try prepareFolders(in: parent)
        let fixture = try TextFilterCoordinatorTests.makeController()
        let owner = fixture.controller
        defer { owner.close() }
        await owner.setFileTreeRoot(files.original, accessURL: files.replacement)
        #expect(owner.currentQuickOpenOrigin == nil)
        #expect(owner.folderSearchModel.root == nil)
        #expect(owner.fileTreeModel.root == nil)
    }

    @Test func changingTheSourceWhileAnExistingTabAdoptsARootPreventsAssociation() async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let files = try prepareFolders(in: parent)
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        await coordinator.openDocument(at: files.first, folderRoot: files.original)
        await coordinator.openDocument(at: files.second, useAmbientWindow: false)
        let source = try #require(coordinator.controllerForDocument(url: files.first))
        let destination = try #require(coordinator.controllerForDocument(url: files.second))
        try #require(destination.model.folderURL == nil)
        var entered = false
        destination.beforeRootRebuild = {
            entered = true
            await source.setFileTreeRoot(files.replacement)
        }
        let operation = try #require(coordinator.openTreeItem(files.second, in: source.fileTreeModel))
        await operation.value
        destination.beforeRootRebuild = nil
        #expect(entered)
        #expect(destination.model.folderURL == nil)
        #expect(destination.fileTreeModel.root == nil)
        #expect(destination.folderSearchModel.root == nil)
        #expect(destination.currentQuickOpenOrigin == nil)
        #expect(destination.model.activeDocument?.text == "chosen")

        await source.setFileTreeRoot(files.original)
        let retry = try #require(coordinator.openTreeItem(files.second, in: source.fileTreeModel))
        await retry.value
        #expect(destination.model.folderURL == files.original.standardizedFileURL)
        #expect(destination.fileTreeModel.selectedURL == files.second)
        #expect(destination.currentQuickOpenOrigin != nil)
    }
}

extension DocumentActionOwnershipTests {
    @Test(arguments: [false, true])
    func aQueuedSidebarOpenCannotReplaceAnotherWindowsFolderChoice(_ ready: Bool) async throws {
        let parent = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let files = try prepareFolders(in: parent)
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        await coordinator.openDocument(at: files.first, folderRoot: files.original)
        await coordinator.openDocument(at: files.second, useAmbientWindow: false)
        let source = try #require(coordinator.controllerForDocument(url: files.first))
        let destination = try #require(coordinator.controllerForDocument(url: files.second))
        let replacement = files.replacement.standardizedFileURL
        let chosen = replacement.appendingPathComponent("chosen.md")
        try Data("other".utf8).write(to: chosen)
        let gate = FolderSearchGate()
        defer { gate.release() }
        if ready {
            destination.model.setFolderRoot(replacement)
            await destination.setFileTreeRoot(replacement)
            destination.fileTreeModel.selectedURL = chosen
        } else {
            destination.beforeRootRebuild = { [weak destination] in
                destination?.beforeRootRebuild = nil
                await gate.wait()
            }
            coordinator.documentOpens.onEnqueue = { [weak coordinator] in
                coordinator?.openFolder(replacement, in: destination)
            }
        }
        let operation = try #require(coordinator.openTreeItem(files.second, in: source.fileTreeModel))
        if !ready {
            try #require(await FolderSearchGate.waitForEntry(gate.entered))
        }
        await operation.value
        coordinator.documentOpens.onEnqueue = nil
        #expect(destination.model.folderURL == replacement)
        #expect(destination.fileTreeModel.selectedURL == (ready ? chosen : nil))
        #expect(destination.fileTreeModel.renamingURL == nil)
        #expect(destination.fileTreeModel.root == (ready ? replacement : nil))
        gate.release()
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true], [false, true])
    func savingSessionCannotAuthorizeARetargetedFolderAlias(retarget: Bool, queued: Bool) async throws {
        try await verifyFolderAlias(retarget: retarget, queued: queued, duringWrite: false)
    }

    @Test(arguments: [false, true])
    func retargetDuringRecoveryRetiresBothCapturedFolderFields(queued: Bool) async throws {
        try await verifyFolderAlias(retarget: true, queued: queued, duringWrite: true)
    }

    private func verifyFolderAlias(retarget: Bool, queued: Bool, duringWrite: Bool) async throws {
        let (coordinator, directory) = try await makeCoordinatorWithADirtySession()
        defer {
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: directory)
        }
        let files = FileManager.default
        let chosen = directory.appendingPathComponent("A", isDirectory: true)
        let replacement = directory.appendingPathComponent("B", isDirectory: true)
        let alias = directory.appendingPathComponent("alias", isDirectory: true)
        for url in [chosen, replacement] {
            try files.createDirectory(at: url, withIntermediateDirectories: false)
        }
        try files.createSymbolicLink(at: alias, withDestinationURL: chosen)
        await coordinator.restoreSession()
        let owner = try #require(coordinator.controllers.first)
        owner.model.setFolderRoot(alias)
        let gate = FolderSearchGate()
        defer { gate.release() }
        if queued {
            owner.beforeRootRebuild = { await gate.wait() }
            owner.enqueueFileTreeRoot(alias, accessURL: chosen)
            try #require(await FolderSearchGate.waitForEntry(gate.entered))
        } else {
            await owner.setFileTreeRoot(alias, accessURL: chosen)
            try #require(owner.fileTreeModel.selectedRootIsCurrent)
        }
        if retarget {
            try retargetFolderAlias(alias, to: replacement, duringWrite: duringWrite, coordinator: coordinator)
            if !duringWrite {
                try #require(!owner.fileTreeModel.selectedRootIsCurrent)
            }
        }
        let result = await coordinator.saveSessionForTermination()
        try #require(result.persisted)
        let saved = try #require(coordinator.sessionStore.loadSession()?.tabs.first)
        if duringWrite {
            #expect(saved.folderRootBookmark == nil && saved.folderRootAlias == nil)
        }
        try verifySavedFolder(saved, alias: alias, chosen: chosen, replacement: replacement, retarget: retarget)
        #expect(owner.model.activeDocument?.text == "unsaved")
    }

    private func verifySavedFolder(_ saved: TabRecord, alias: URL, chosen: URL, replacement: URL,
                                   retarget: Bool) throws {
        if let bookmark = saved.folderRootBookmark {
            var stale = false
            let resolved = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope],
                                   relativeTo: nil, bookmarkDataIsStale: &stale)
            #expect(PhysicalFileIdentity.matches(resolved, chosen))
            #expect(!PhysicalFileIdentity.matches(resolved, replacement))
            if !retarget {
                #expect(saved.folderRootAlias == alias)
            }
        } else {
            #expect(retarget)
            #expect(saved.folderRootAlias == nil)
        }
    }

    private func retargetFolderAlias(_ alias: URL, to replacement: URL, duringWrite: Bool,
                                     coordinator: WindowCoordinator) throws {
        let change = {
            try FileManager.default.removeItem(at: alias)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: replacement)
        }
        if duringWrite {
            coordinator.afterSessionRecoveryPersisted = {
                coordinator.afterSessionRecoveryPersisted = nil
                do {
                    try change()
                } catch {
                    Issue.record(error)
                }
            }
        } else {
            try change()
        }
    }
}
