import AppKit
import AppSettings
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import Testing
import Themes
import Workspace

/// `WindowCoordinator.openRecentFile(_:)` (EPIC-22 issue #112, Slice 6c). An
/// independent hostile review of this slice found a real bug here: the
/// method opened `resolution.accessURL` (the security-scoped bookmark's
/// physical, symlink-*resolved* target) instead of `resolution.lexicalURL`
/// (the user-facing path actually recorded/clicked) — unlike its own doc
/// comment's claim to mirror `openRecentFolder(_:)`, which deliberately
/// opens the lexical alias and keeps `accessURL` separate. For an ordinary
/// file the two URLs are identical, so this only surfaces when some
/// COMPONENT of the recorded path is a symlink — a symlinked PARENT
/// DIRECTORY (e.g. an aliased folder on the user's Desktop), not the file
/// itself: `FileStore.readSnapshot`'s own `metadata(at:)` uses
/// `FileManager.attributesOfItem(atPath:)`, which does not traverse a
/// symlink at the FINAL path component, so a file that is *itself* a
/// symlink can never successfully open at all (`.notRegularFile`) — this is
/// a separate, pre-existing `FileStore` limitation, unrelated to this fix,
/// so this test does not exercise that case.
@MainActor
@Suite("WindowCoordinator recent files")
struct WindowCoordinatorRecentFileTests {
    private static func makeCoordinatorAndController() -> (WindowCoordinator, WindowController) {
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

    @Test func openingARecentFileThroughASymlinkedParentDirectoryOpensTheLexicalPath() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let realDirectory = base.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: realDirectory, withIntermediateDirectories: true)
        let realFile = realDirectory.appendingPathComponent("note.md")
        try Data().write(to: realFile)

        let aliasDirectory = base.appendingPathComponent("alias", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: aliasDirectory, withDestinationURL: realDirectory)
        let lexicalFile = aliasDirectory.appendingPathComponent("note.md")

        let (coordinator, _) = Self.makeCoordinatorAndController()
        defer { coordinator.controllers.forEach { $0.close() } }
        // Records against the lexical (through-the-symlinked-directory)
        // path, exactly like a real `openDocument(at: lexicalFile)` would
        // (`RecentFileDocuments.record(_:)` keys on whatever URL is passed
        // in). `resolve(_:)` bookmarks/resolves against the PHYSICAL target
        // (`resolvingSymlinksInPath()`), so `resolution.accessURL` here is
        // `realFile`, genuinely different from `resolution.lexicalURL`.
        coordinator.recentFileDocuments.record(lexicalFile)
        let resolution = try #require(coordinator.recentFileDocuments.resolve(lexicalFile))
        #expect(resolution.lexicalURL.standardizedFileURL == lexicalFile.standardizedFileURL)
        #expect(resolution.accessURL.standardizedFileURL == realFile.standardizedFileURL)

        let controllersBefore = coordinator.controllers.count
        let opening = try #require(coordinator.openRecentFile(lexicalFile))
        await opening.value
        #expect(coordinator.controllers.count == controllersBefore + 1)

        let opened = try #require(coordinator.controllers.last)
        #expect(
            opened.model.activeDocument?.fileURL?.standardizedFileURL == lexicalFile.standardizedFileURL,
            "must reopen the lexical path, not silently resolve to its real target"
        )
    }

    @Test func recentOpenMustNotFollowAnUnrelatedReplacementBeforeTheMainActorYields() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = root.appendingPathComponent("selected.md")
        let other = root.appendingPathComponent("other.md")
        try Data("chosen".utf8).write(to: selected)
        try Data("other".utf8).write(to: other)
        let (coordinator, _) = Self.makeCoordinatorAndController()
        defer { coordinator.controllers.forEach { $0.close() } }
        coordinator.recentFileDocuments.record(selected)
        coordinator.recentFileDocuments.record(other)
        let count = coordinator.controllers.count
        let pending = try #require(coordinator.openRecentFile(selected))
        try FileManager.default.moveItem(at: selected, to: root.appendingPathComponent("moved.md"))
        try Data("different".utf8).write(to: selected)
        await pending.value
        #expect(coordinator.controllers.count == count)
        #expect(coordinator.recentFileDocuments.documents.first?.standardizedFileURL == other.standardizedFileURL)
        #expect(try Data(contentsOf: selected) == Data("different".utf8))
    }

    @Test func recentOpenRevalidatesThePathAfterLoadingTheFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("note.md")
        try Data("chosen".utf8).write(to: file)
        let (coordinator, _) = Self.makeCoordinatorAndController()
        defer { coordinator.controllers.forEach { $0.close() } }
        coordinator.recentFileDocuments.record(file)
        let count = coordinator.controllers.count
        var changed = false
        coordinator.afterFolderSearchFileLoad = {
            do {
                try Data("new object".utf8).write(to: file, options: .atomic)
                changed = true
            } catch {
                Issue.record(error)
            }
        }
        let opening = try #require(coordinator.openRecentFile(file))
        await opening.value
        #expect(changed)
        #expect(coordinator.controllers.count == count)
        #expect(try Data(contentsOf: file) == Data("new object".utf8))
    }

    @Test func openingAnOrdinaryRecentFileOpensItAndRePromotesIt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let fileA = root.appendingPathComponent("a.md")
        let fileB = root.appendingPathComponent("b.md")
        try Data().write(to: fileA)
        try Data().write(to: fileB)

        let (coordinator, _) = Self.makeCoordinatorAndController()
        defer { coordinator.controllers.forEach { $0.close() } }
        coordinator.recentFileDocuments.record(fileA)
        coordinator.recentFileDocuments.record(fileB)
        #expect(coordinator.recentFileDocuments.documents.first?.standardizedFileURL == fileB.standardizedFileURL)

        let controllersBefore = coordinator.controllers.count
        let opening = try #require(coordinator.openRecentFile(fileA))
        await opening.value
        #expect(coordinator.controllers.count == controllersBefore + 1)

        let opened = try #require(coordinator.controllers.last)
        #expect(opened.model.activeDocument?.fileURL?.standardizedFileURL == fileA.standardizedFileURL)
        // Reopening re-promotes it to the front, the same MRU behavior
        // `openRecentFolder`/`openFolder` already give recent folders.
        #expect(coordinator.recentFileDocuments.documents.first?.standardizedFileURL == fileA.standardizedFileURL)
    }
}

extension DocumentWindowSettingsTests {
    @Test(arguments: [false, true], [false, true])
    func deferredNavigationPreservesNewerTab(recent: Bool, existing: Bool) async throws {
        let domain = "delayed-document-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
            .appendingPathComponent("target.md")
        let original = Data("Link target".utf8)
        try original.write(to: url)
        if existing {
            await coordinator.openDocument(at: url)
        } else {
            coordinator.recentFileDocuments.record(url)
            coordinator.newDocument()
        }
        let host = try #require(coordinator.controllers.first)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(host)]?.value
        let originalWindow = try #require(host.window)
        let originalID = try #require(host.model.tabStore.activeTabID?.uuidString)
        try await OutlineActionOwnershipTests().waitFor {
            originalWindow.contentView?.layoutSubtreeIfNeeded()
            return host.editorStore.existingSystem(for: originalID)?.textView.window === originalWindow
        }
        let queue = coordinator.documentOpens
        var opening: Task<Void, Never>?
        var enqueued = false
        var selected: NewerTab?
        // Run the arrangement inside the first operation. Starting the
        // fixture is not a race with the real file-open deadline.
        await queue.run(key: WindowCoordinator.openSerializationKey(for: url)) {
            (opening, enqueued) = await self.observeAdmission(on: queue) {
                recent ? coordinator.openRecentFile(url) : coordinator.openPreviewDocument(url)
            }
            guard enqueued else { return }
            selected = await self.selectNewerTab(coordinator, relativeTo: host)
        }
        // Drain even a late request before tearing down its window.
        await opening?.value
        guard enqueued else { return }
        let choice = try #require(selected)
        let target = try #require(coordinator.controllerForDocument(url: url))
        try verifyTyping(in: choice.window, owner: choice.owner, tab: choice.tab, target: target, url: url)
        let later = recent ? coordinator.openRecentFile(url) : coordinator.openPreviewDocument(url)
        await later?.value
        #expect(target.window?.isKeyWindow == true)
    }

    private func observeAdmission(
        on queue: KeyedSerialRunner<String>, request: () -> Task<Void, Never>?
    ) async -> (Task<Void, Never>?, Bool) {
        let (events, signal) = AsyncStream<Void>.makeStream()
        var admission: ContinuousClock.Instant?
        queue.onEnqueue = {
            if admission == nil {
                admission = .now
            }
            signal.yield(())
        }
        defer { queue.onEnqueue = nil }
        guard let opening = request() else {
            Issue.record("The recent file did not resolve to an open request")
            return (nil, false)
        }
        // Time the actual admission. A busy test host may resume the
        // stream consumer after the two seconds even for a timely request.
        let start = ContinuousClock.now
        let limit = Duration.seconds(2)
        _ = await FolderSearchGate.waitForEntry(events, timeout: limit)
        guard let admission else {
            Issue.record("No file request entered the queue before the wait ended")
            return (opening, false)
        }
        let elapsed = start.duration(to: admission)
        #expect(elapsed <= limit)
        return (opening, elapsed <= limit)
    }

    private struct NewerTab {
        let owner: WindowController
        let tab: WorkspaceTab
        let window: NSWindow
    }

    private func selectNewerTab(
        _ coordinator: WindowCoordinator, relativeTo host: WindowController
    ) async -> NewerTab? {
        coordinator.newDocument(addAsTab: true, relativeTo: host.window)
        guard let owner = coordinator.controllers.first(where: { $0 !== host }) else { return nil }
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        guard let tab = owner.model.tabStore.activeTab, let window = owner.window else { return nil }
        // The file request must still be queued when the user chooses this tab.
        window.makeKeyAndOrderFront(nil)
        for _ in 0 ..< 100 where !window.isKeyWindow {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return window.isKeyWindow ? NewerTab(owner: owner, tab: tab, window: window) : nil
    }

    private func verifyTyping(
        in window: NSWindow, owner: WindowController, tab: WorkspaceTab, target: WindowController, url: URL
    ) throws {
        let key = try #require(NSApp.keyWindow)
        #expect(key === window)
        #expect(window.tabGroup?.selectedWindow === window)
        let keypress = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: key.windowNumber,
            context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
        ))
        key.sendEvent(keypress)
        #expect(owner.editorStore.existingSystem(for: tab.id.uuidString)?.text == "a")
        #expect(target.model.activeDocument?.text == "Link target")
        #expect(try Data(contentsOf: url) == Data("Link target".utf8))
    }

    @Test func focusingAlreadyOpenDocumentCannotPromoteAReplacement() async throws {
        let domain = "already-open-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
            .appendingPathComponent("original.md")
        try Data("editor".utf8).write(to: url)
        await coordinator.openDocument(at: url)
        let owner = try #require(coordinator.controllerForDocument(url: url))
        owner.externalFileController.dispose()
        let earlier = try #require(coordinator.recentFileDocuments.resolve(url))
        try Data("other".utf8).write(to: url, options: .atomic)
        try #require(!earlier.isCurrent)
        await coordinator.openDocument(at: url)
        #expect(coordinator.controllers.count == 1)
        #expect(owner.model.activeDocument?.text == "editor")
        #expect(coordinator.recentFileDocuments.resolve(url) == nil)
        #expect(try Data(contentsOf: url) == Data("other".utf8))
    }
}
