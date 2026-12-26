import AppSettings
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import Testing
import Themes
import Workspace

/// #183 F19 — results opened from Quick Open / Folder Search keep the folder's
/// own identity, and a root switch invalidates Quick Open before anything else.
@MainActor
@Suite("Navigation origin (#183 F19)")
struct NavigationOriginTests {
    private func makeController() -> (WindowCoordinator, WindowController) {
        let preferences = FileTreePreferences.isolated()
        let coordinator = WindowCoordinator(
            sessionStore: SessionViewStateRoundTripTests.MemorySessionStore(),
            recoveryBuffer: .isolatedForTest(),
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: AppSettingsModel(),
            workspaceStateStore: TestWorkspaceStateStore()
        )
        let controller = WindowController(
            model: coordinator.makeWindowModel(),
            coordinator: coordinator,
            themeController: coordinator.themeController,
            grammarRegistry: coordinator.grammarRegistry,
            fileTreePreferences: preferences
        )
        coordinator.controllers = [controller]
        return (coordinator, controller)
    }

    private func tempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func aSymlinkRootKeepsItsLexicalPathForFolderSearchWhileSearchingThePhysicalRoot() async throws {
        let base = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let real = base.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = base.appendingPathComponent("link", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let (_, controller) = makeController()

        await controller.setFileTreeRoot(link, accessURL: real)

        #expect(controller.folderSearchModel.lexicalRoot == link.standardizedFileURL)
        #expect(controller.folderSearchModel.root == controller.fileTreeModel.rootAccessURL)
        #expect(controller.folderSearchModel.root != controller.folderSearchModel.lexicalRoot)
    }

    @Test(arguments: [false, true], [false, true])
    func quickOpenSelectsTheNestedRowInNewAndExistingTabs(linked: Bool, existing: Bool) async throws {
        let parent = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("Workspace", isDirectory: true)
        let nested = root.appendingPathComponent("Nested", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let physical = linked ? parent.appendingPathComponent("Outside", isDirectory: true) : nested
        try FileManager.default.createDirectory(at: physical, withIntermediateDirectories: true)
        if linked {
            try FileManager.default.createSymbolicLink(at: nested, withDestinationURL: physical)
        }
        let source = root.appendingPathComponent("Start.md")
        let target = nested.appendingPathComponent("Maple.md")
        try Data("start".utf8).write(to: source)
        try Data("chosen".utf8).write(to: target)

        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer { coordinator.controllers.forEach { $0.close() } }
        if existing {
            await coordinator.openDocument(at: target, folderRoot: root)
        }
        let previous = coordinator.controllerForDocument(url: target)
        #expect((previous != nil) == existing)
        await coordinator.openDocument(at: source, folderRoot: root)
        let owner = try #require(coordinator.controllerForDocument(url: source))
        let window = try #require(owner.window)
        let origin = try #require(owner.currentQuickOpenOrigin)
        let gate = QuickOpenActionGate(index: owner.workspaceFileIndex) { owner.currentQuickOpenOrigin }
        try await coordinator.openQuickOpenItem(
            #require(WorkspaceFileSelection(target)), origin: origin, controller: owner, window: window, gate: gate
        )

        let result = try #require(coordinator.controllerForDocument(url: target))
        if existing {
            #expect(previous === result)
        }
        #expect(result.model.activeDocument?.text == "chosen")
        #expect(result.model.activeDocument?.fileURL == target)
        #expect(result.fileTreeModel.root == root.standardizedFileURL)
        #expect(result.fileTreeModel.rootAccessURL == origin.accessRoot)
        #expect(result.fileTreeModel.containsCurrentNode(target))
        #expect(result.fileTreeModel.selectedURL == target)
        await result.fileTreeModel.rescanExpandedDirectories()
        #expect(result.fileTreeModel.selectedURL == target)
    }

    @Test func clearingTheRootClearsTheLexicalRootToo() async throws {
        let base = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let (_, controller) = makeController()
        await controller.setFileTreeRoot(base)
        #expect(controller.folderSearchModel.lexicalRoot != nil)

        await controller.setFileTreeRoot(nil)

        #expect(controller.folderSearchModel.lexicalRoot == nil)
    }

    @Test func aRootSwitchClosesAnOpenQuickOpenPanel() async throws {
        let first = try tempDirectory()
        let second = try tempDirectory()
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let (coordinator, controller) = makeController()
        await controller.setFileTreeRoot(first)
        let panel = QuickOpenPanel(
            coordinator: coordinator,
            originController: controller,
            index: controller.workspaceFileIndex
        )
        coordinator.quickOpen = panel

        await controller.setFileTreeRoot(second)

        #expect(coordinator.quickOpen == nil)
    }

    /// Authority review (2026-10-11), F2: the Replace run was retired only after the new root's tree and index
    /// rebuild had been awaited, so the old run kept writing old-root files in the meantime.
    @Test func aRootSwitchRetiresTheReplaceRunBeforeTheRebuildIsAwaited() async throws {
        let base = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let first = base.appendingPathComponent("first", isDirectory: true)
        let second = base.appendingPathComponent("second", isDirectory: true)
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        let (_, controller) = makeController()
        await controller.setFileTreeRoot(first)
        let longRunning = Task<Void, Never> { _ = try? await Task.sleep(for: .seconds(30)) }
        controller.folderSearchModel.replaceTask = longRunning
        controller.folderSearchModel.isReplacing = true
        defer { longRunning.cancel() }

        struct Observed { let taskCleared: Bool, cancelled: Bool, replacing: Bool }
        var retiredBeforeRebuild: Observed?
        controller.beforeRootRebuild = {
            retiredBeforeRebuild = Observed(
                taskCleared: controller.folderSearchModel.replaceTask == nil,
                cancelled: longRunning.isCancelled,
                replacing: controller.folderSearchModel.isReplacing
            )
        }

        await controller.setFileTreeRoot(second)

        #expect(retiredBeforeRebuild?.taskCleared == true, "the run is retired before the rebuild is awaited")
        #expect(retiredBeforeRebuild?.cancelled == true)
        #expect(retiredBeforeRebuild?.replacing == false)
    }
}
