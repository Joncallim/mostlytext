import AppKit
import AppSettings
import CommandBridge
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

    func makeCoordinatorWithADirtySession(isolateDocument: Bool = false) async throws -> (WindowCoordinator, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        // Isolate controlled writes from directory notifications. Folder-open tests
        // need the original document at the top of their chosen folder.
        let documents = isolateDocument ? root.appendingPathComponent("Documents", isDirectory: true) : root
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        let file = documents.appendingPathComponent("doc.md")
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
            workspaceStateStore: WorkspaceStateStore(defaults: defaults, readingDefaults: defaults)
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
        let (coordinator, root) = try await makeCoordinatorWithADirtySession(isolateDocument: true)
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
        try await prepareRestoredDraftSave(coordinator, original: tab)
        #expect(await coordinator.saveSession())
        try await checkRestoredDraft(coordinator, original: tab, sessionURL: sessionURL, pinned: true)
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

extension LaunchRestoreSettlingTests {
    func whileWelcomeIsVisible(
        twoClean: Bool = false, reading: Bool = false,
        _ run: (WindowCoordinator, URL, URL) async throws -> Void
    ) async throws {
        let (coordinator, root) = try await makeCoordinatorWithADirtySession()
        defer {
            coordinator.firstRunWindow?.close()
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }
        let clean = root.appendingPathComponent("other.md")
        try Data("other".utf8).write(to: clean)
        let dirty = try #require(coordinator.launchSession?.tabs.first)
        var cleanTab = TabRecord(id: UUID(), fileURL: clean, documentRecoveryEpoch: UUID())
        if reading {
            try Data("ab\r\ncd".utf8).write(to: clean)
            cleanTab.baseSHA256 = try FileDocument(fileURL: clean, recoveryBuffer: coordinator.recoveryBuffer)
                .load().baselineSHA256
            cleanTab.previewLayout = .previewOnly
            let hint = try PreviewReadingPosition(
                recoveryEpoch: #require(cleanTab.documentRecoveryEpoch), sourceSHA256: #require(cleanTab.baseSHA256),
                line: 2
            )
            coordinator.workspaceStateStore.previewReadingPositions = [cleanTab.id: hint]
            cleanTab.scrollOffset = 17
        }
        var tabs = [dirty, cleanTab]
        if twoClean {
            let second = root.appendingPathComponent("second.md")
            try Data("second".utf8).write(to: second)
            tabs.append(TabRecord(id: UUID(), fileURL: second))
        }
        let session = WorkspaceSession(tabs: tabs, activeTabID: twoClean ? cleanTab.id : dirty.id)
        try #require(coordinator.sessionStore.saveSessionVerified(session))
        coordinator.launchSession = session
        coordinator.launchRecovery = try await SessionRecovery(session: session, buffer: coordinator.recoveryBuffer)
        coordinator.firstRunWindow = FirstRunWindowController(onStartWriting: {}, onOpenSample: {}, onClose: {})
        try await run(coordinator, clean, root.appendingPathComponent("Recovery"))
    }

    @Test(arguments: [false, true])
    func dismissalRacingARealWaitingCommandKeepsOneEditorAndOneLifetime(_ atomic: Bool) async throws {
        try await whileWelcomeIsVisible { coordinator, clean, _ in
            let gate = FolderSearchGate()
            defer { gate.release() }
            coordinator.afterFolderSearchFileLoad = { await gate.wait() }
            let receiver = coordinator.makeCommandReceiver()
            let request = try CommandOpenRequest(paths: [clean.path], wait: true)
            let mailbox = CommandReplyMailbox()
            try receiver.submit(
                CommandValidatedInput(request: request, bytes: nil),
                subscriber: UUID(),
                mailbox: mailbox
            )
            try #require(await FolderSearchGate.waitForEntry(gate.entered))
            if atomic {
                let before = WindowCoordinator.openSerializationKey(for: clean)
                try Data("updated".utf8).write(to: clean, options: .atomic)
                try #require(WindowCoordinator.openSerializationKey(for: clean) != before)
            }
            let winner = try await restoreWhileCommandIsHeld(
                coordinator, url: clean, gate: gate, atomic: atomic
            )
            #expect(mailbox.snapshot?.events.isEmpty != false)
            gate.release()
            await coordinator.awaitLaunchRestore()
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while mailbox.snapshot?.events.isEmpty != false, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(mailbox.snapshot?.events == [.accepted(requestID: request.id, openedCount: 1, failures: [])])
            #expect(coordinator.controllers.count == 2)
            #expect(await coordinator.saveSession())
            let target = try #require(coordinator.controllerForDocument(url: clean))
            if let winner {
                #expect(target === winner)
            }
            #expect(target.model.activeDocument?.text == (atomic ? "updated" : "other"))
            target.window?.close()
            #expect(mailbox.snapshot?.events.last == .finished(requestID: request.id))
        }
    }

    private func restoreWhileCommandIsHeld(
        _ coordinator: WindowCoordinator, url: URL, gate: FolderSearchGate, atomic: Bool
    ) async throws -> WindowController? {
        let enqueued = AsyncStream<Void>.makeStream()
        coordinator.documentOpens.onEnqueue = { enqueued.continuation.yield(()) }
        defer { coordinator.documentOpens.onEnqueue = nil }
        coordinator.firstRunWindow?.close()
        coordinator.firstRunWindow = nil
        coordinator.scheduleSessionRestore { false }
        do {
            // A restore which never joins the queue cannot satisfy this
            // assertion just by finishing. Keep the original admission bound.
            try #require(await FolderSearchGate.waitForEntry(enqueued.stream))
            guard atomic else {
                #expect(coordinator.controllerForDocument(url: url) == nil)
                return nil
            }
            // A new inode has a separate admission lane. Require its window
            // and updated text while the stale command read is still held.
            let restored = AsyncStream<Void>.makeStream()
            Task { @MainActor in
                await coordinator.awaitLaunchRestore()
                restored.continuation.yield(())
            }
            try #require(await FolderSearchGate.waitForEntry(restored.stream, timeout: .seconds(5)))
            let target = try #require(coordinator.controllerForDocument(url: url))
            try #require(target.model.activeDocument?.text == "updated")
            return target
        } catch {
            gate.release()
            await coordinator.awaitLaunchRestore()
            throw error
        }
    }

    @Test func closingADeferredTabDoesNotReopenItWhenTheNextFileArrives() async throws {
        try await whileWelcomeIsVisible(twoClean: true) { coordinator, clean, _ in
            await coordinator.settleLaunchRestoration()
            let second = clean.deletingLastPathComponent().appendingPathComponent("second.md")
            let gate = FolderSearchGate()
            defer { gate.release() }
            let queue = coordinator.documentOpens
            let blocked = Task { @MainActor in
                await queue.run(key: WindowCoordinator.openSerializationKey(for: second)) { await gate.wait() }
            }
            try #require(await FolderSearchGate.waitForEntry(gate.entered))
            let (events, reached) = AsyncStream<Void>.makeStream()
            queue.onEnqueue = {
                if coordinator.controllerForDocument(url: clean) != nil {
                    reached.yield(())
                }
            }
            defer { queue.onEnqueue = nil }
            coordinator.firstRunWindow?.close()
            coordinator.firstRunWindow = nil
            coordinator.scheduleSessionRestore { false }
            try #require(await FolderSearchGate.waitForEntry(events))
            let first = try #require(coordinator.controllerForDocument(url: clean))
            let retired = try #require(first.window)
            retired.animationBehavior = .none
            defer {
                if retired.isVisible {
                    retired.close()
                }
            }
            // A user close includes the asynchronous recovery retirement.
            retired.performClose(nil)
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while !first.isClosed, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(first.isClosed && coordinator.controllerForDocument(url: clean) == nil)
            try #require(!retired.isVisible)
            #expect(WindowCoordinator.tabHost(retired) == nil)
            gate.release()
            await blocked.value
            await coordinator.awaitLaunchRestore()
            let current = try #require(coordinator.controllerForDocument(url: second))
            let window = try #require(current.window)
            #expect(current.model.activeDocument?.text == "second")
            #expect(!retired.isVisible)
            #expect(window.tabGroup?.windows.contains(retired) != true)
            #expect(window.isVisible)
            #expect(coordinator.controllerForDocument(url: clean) == nil)
            #expect(coordinator.controllers.count == 2)
            #expect(await coordinator.saveSession())
        }
    }

    @Test func welcomeRefreshesCleanFilesWithoutReopeningRecovery() async throws {
        try await whileWelcomeIsVisible(reading: true) { coordinator, clean, recovery in
            await coordinator.settleLaunchRestoration()
            try #require(coordinator.controllers.count == 1)
            try Data("ef\r\ngh".utf8).write(to: clean, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: recovery.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: recovery.path) }
            coordinator.firstRunWindow?.close()
            coordinator.firstRunWindow = nil
            coordinator.scheduleSessionRestore { false }
            await coordinator.awaitLaunchRestore()
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: recovery.path)
            #expect(coordinator.controllers.count == 2)
            let restored = try #require(coordinator.controllerForDocument(url: clean))
            #expect(restored.model.activeDocument?.text == "ef\r\ngh")
            let tab = try #require(restored.model.tabStore.activeTab)
            let editor = try #require(restored.editorStore.existingSystem(for: tab.id.uuidString))
            restored.window?.makeKeyAndOrderFront(nil)
            let navigation = restored.markdownPreviewNavigation
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while ContinuousClock.now < deadline, navigation.restoringTabID != nil {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(navigation.displayedFrame != nil)
            #expect(navigation.restoringTabID == nil)
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == nil)
            #expect(editor.scrollOffset == 17)
            #expect(await coordinator.saveSession())
            #expect(coordinator.workspaceStateStore.previewReadingPositions[tab.id] == nil)
        }
    }
}
