import AppKit
import EditorCore
import FileCore
import FileTree
import Foundation
@testable import MacDown2
import Testing
import TextSearch
import Workspace

@MainActor
struct DirectoryLinkActionTests {
    enum Entry: CaseIterable { case search, quickOpen, tree }
    enum Change: CaseIterable { case none, queued, loaded }

    @MainActor private struct Folder {
        let parent: URL
        let root: URL
        let first: URL
        let second: URL
        let link: URL
        let source: URL
        let target: URL

        init() throws {
            let base = try TextFilterCoordinatorTests.makeTemporaryDirectory()
            parent = base
            root = base.appendingPathComponent("root", isDirectory: true)
            first = base.appendingPathComponent("A", isDirectory: true)
            second = base.appendingPathComponent("B", isDirectory: true)
            link = root.appendingPathComponent("group", isDirectory: true)
            source = root.appendingPathComponent("start.md")
            target = link.appendingPathComponent("chosen.md")
            for folder in [root, first, second] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            }
            try Data("Start".utf8).write(to: source)
            try Data("needle in A".utf8).write(to: first.appendingPathComponent("chosen.md"))
            try Data("other in B".utf8).write(to: second.appendingPathComponent("chosen.md"))
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first)
        }

        func replaceLink() throws {
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second)
        }
    }

    @Test(arguments: Entry.allCases, Change.allCases)
    func aChosenFileDoesNotFollowALaterDirectoryLink(entry: Entry, change: Change) async throws {
        let folder = try Folder()
        defer { try? FileManager.default.removeItem(at: folder.parent) }
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        await coordinator.openDocument(at: folder.source, folderRoot: folder.root)
        let owner = try #require(coordinator.controllerForDocument(url: folder.source))
        // Keep the real index publication constant. A future rescan cannot
        // be the admission check for the current click.
        owner.stopWorkspaceEvents()
        let recent = coordinator.recentFileDocuments.documents
        var changed = false
        let retarget = {
            do {
                try folder.replaceLink()
                changed = true
            } catch { Issue.record(error) }
        }
        if change == .queued {
            coordinator.documentOpens.onEnqueue = retarget
        } else if change == .loaded {
            coordinator.afterFolderSearchFileLoad = { retarget() }
        }
        switch entry {
        case .search:
            try await selectSearchResult(owner, coordinator: coordinator)
        case .quickOpen:
            try await selectQuickOpenResult(owner, coordinator: coordinator, folder: folder)
        case .tree:
            let operation = try #require(coordinator.openTreeItem(folder.target, in: owner.fileTreeModel))
            await operation.value
        }
        coordinator.documentOpens.onEnqueue = nil
        coordinator.afterFolderSearchFileLoad = nil
        #expect(changed == (change != .none))
        #expect(owner.model.activeDocument?.text == "Start")
        if change == .none {
            let opened = try #require(coordinator.controllerForDocument(url: folder.target))
            #expect(opened.model.activeDocument?.text == "needle in A")
        } else {
            #expect(coordinator.controllers.count == 1)
            #expect(coordinator.recentFileDocuments.documents == recent)
            #expect(coordinator.pendingFolderSearchReveals.isEmpty)
        }
    }

    private func selectSearchResult(_ owner: WindowController, coordinator: WindowCoordinator) async throws {
        let model = owner.folderSearchModel
        model.query = "needle"
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while model.presentedResults.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let row = try #require(model.presentedResults.first)
        let range = try #require(model.matchRange(in: row, at: 0))
        let origin = FolderSearchOrigin(
            controller: owner, generation: owner.workspaceRootRequestGeneration,
            lexicalRoot: row.lexicalRoot, accessRoot: row.accessRoot, presentedResult: row
        )
        try #require(origin.isCurrent)
        await coordinator.openFolderSearchResult(
            relativePath: row.match.relativePath, root: row.lexicalRoot,
            folderAccessURL: row.accessRoot, range: range, origin: origin
        )
    }

    private func selectQuickOpenResult(
        _ owner: WindowController, coordinator: WindowCoordinator, folder: Folder
    ) async throws {
        let window = try #require(owner.window)
        let origin = try #require(owner.currentQuickOpenOrigin)
        let gate = QuickOpenActionGate(index: owner.workspaceFileIndex) { owner.currentQuickOpenOrigin }
        let snapshot = await owner.workspaceFileIndex.querySnapshot("chosen")
        let path = try #require(snapshot.paths.first)
        let row = QuickOpenModel.PresentedResult(
            path: path, publishedGeneration: snapshot.publishedGeneration, queryGeneration: 1
        )
        try #require(await gate.admit(row, from: origin))
        try #require(origin.lexicalRoot.appendingPathComponent(path.relativePath) == folder.target)
        try await coordinator.openQuickOpenItem(
            #require(WorkspaceFileSelection(quickOpen: path, root: origin.lexicalRoot)),
            origin: origin, controller: owner, window: window, gate: gate
        )
    }
}

extension DirectoryLinkActionTests {
    enum Target: CaseIterable { case unchanged, differentFile, sameFileInAnotherFolder }

    @Test(arguments: Target.allCases)
    func selectionRemainsBoundToTheDisplayedSearchFile(target: Target) async throws {
        let folder = try Folder()
        defer { try? FileManager.default.removeItem(at: folder.parent) }
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        await coordinator.openDocument(at: folder.target, folderRoot: folder.root)
        let owner = try #require(coordinator.controllerForDocument(url: folder.target))
        owner.stopWorkspaceEvents()
        let model = owner.folderSearchModel
        model.query = "needle"
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while model.presentedResults.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let row = try #require(model.presentedResults.first)
        let index = await owner.workspaceFileIndex.querySnapshot("chosen")
        let path = try #require(index.paths.first)
        let tab = try #require(owner.model.tabStore.activeTab)
        let system = try #require(owner.editorStore.existingSystem(for: tab.id.uuidString))
        let original = NSRange(location: 7, length: 0)
        system.selectedRange = original
        let desired = try #require(model.matchRange(in: row, at: 0))
        try #require(desired != original)
        coordinator.pendingFolderSearchReveals[tab.id] = PendingFolderSearchReveal(
            generation: coordinator.folderSearchRequestGate.begin(),
            navigationRevision: coordinator.folderSearchNavigationRevision,
            range: desired, controllerID: ObjectIdentifier(owner),
            originControllerID: ObjectIdentifier(owner), originGeneration: owner.workspaceRootRequestGeneration,
            originLexicalRoot: row.lexicalRoot, originAccessRoot: row.accessRoot, originResult: row
        )
        let retarget = target != .unchanged
        if target == .sameFileInAnotherFolder {
            let other = folder.second.appendingPathComponent("chosen.md")
            try FileManager.default.removeItem(at: other)
            try FileManager.default.linkItem(at: folder.target, to: other)
            try #require(SelectedFileIdentity(url: folder.target) == SelectedFileIdentity(url: other))
        }
        if retarget {
            try folder.replaceLink()
        }
        #expect((WorkspaceFileSelection(quickOpen: path, root: folder.root) != nil) == !retarget)
        #expect((WorkspaceFileSelection(search: row) != nil) == !retarget)
        coordinator.folderSearchEditorLayoutChanged(tabID: tab.id.uuidString)
        #expect(system.selectedRange == (retarget ? original : desired))
        #expect(system.text == "needle in A")
    }
}
