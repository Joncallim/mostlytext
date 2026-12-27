import AppKit
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension DocumentWindowSettingsTests {
    @Test(arguments: [false, true], [false, true])
    func earlierFileOpenPreservesLaterTyping(addAsTab: Bool, existing: Bool) async throws {
        let domain = "application-open-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain, isDirectory: true)
        let url = directory.appendingPathComponent("file.md")
        let original = Data("Original".utf8)
        try original.write(to: url)
        if existing {
            await coordinator.openDocument(at: url)
        } else {
            coordinator.newDocument()
        }
        let host = try #require(coordinator.controllers.first)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(host)]?.value
        let held = FolderSearchGate()
        defer { held.release() }
        coordinator.restoreTask = Task { await held.wait() }
        let opening = coordinator.openApplicationDocuments([url, url])
        try #require(await FolderSearchGate.waitForEntry(held.entered))
        coordinator.newDocument(addAsTab: addAsTab, relativeTo: host.window)
        let owner = try #require(coordinator.controllers.first { $0 !== host })
        let window = try #require(owner.window)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        let tab = try #require(owner.model.tabStore.activeTab)
        try #require(window.isKeyWindow)
        held.release()
        await opening.value
        let target = try #require(coordinator.controllerForDocument(url: url))
        #expect(coordinator.controllers.count == (existing ? 2 : 3))
        let key = try #require(NSApp.keyWindow)
        #expect(key === window)
        if !existing {
            let group = try #require(window.tabGroup)
            #expect(group.windows.contains { $0 === target.window })
            #expect(group.selectedWindow === window)
        }
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: key.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
        ))
        key.sendEvent(event)
        #expect(owner.editorStore.existingSystem(for: tab.id.uuidString)?.text == "a")
        #expect(target.model.activeDocument?.text == "Original")
        #expect(try Data(contentsOf: url) == original)
        await coordinator.openApplicationDocuments([url]).value
        #expect(target.window?.isKeyWindow == true)
        #expect(coordinator.controllers.count == (existing ? 2 : 3))
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func earlierDraftRestoreDoesNotRetargetANewerNewDocument(unsavedOnly: Bool) async throws {
        let (coordinator, root) = try await makeCoordinatorWithADirtySession()
        defer {
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }
        let url = root.appendingPathComponent("doc.md")
        let held = FolderSearchGate()
        defer { held.release() }
        coordinator.restoreTask = Task {
            await held.wait()
            if unsavedOnly {
                await coordinator.restoreUnsavedSessionTabs()
            } else {
                await coordinator.restoreSession()
            }
        }
        let request = coordinator.openApplicationDocuments([url], folder: root)
        try #require(await FolderSearchGate.waitForEntry(held.entered))
        coordinator.newDocument()
        let owner = try #require(coordinator.controllers.first)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        try #require(owner.window?.isKeyWindow == true)
        held.release()
        await request.value
        let target = try #require(coordinator.controllerForDocument(url: url))
        #expect(coordinator.controllers.count == 2)
        #expect(owner.window?.isKeyWindow == true)
        let group = try #require(owner.window?.tabGroup)
        #expect(group.windows.contains { $0 === target.window })
        #expect(group.selectedWindow === owner.window)
        #expect(owner.model.folderURL == nil)
        #expect(target.model.folderURL == root.standardizedFileURL)
        #expect(target.model.activeDocument?.text == "unsaved")
        #expect(try Data(contentsOf: url) == Data("on disk".utf8))
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func lateWelcomeFilesPreserveStartWriting(twoClean: Bool) async throws {
        try await whileWelcomeIsVisible(twoClean: twoClean) { coordinator, clean, _ in
            await coordinator.settleLaunchRestoration()
            let draft = try #require(coordinator.controllers.first)
            coordinator.newDocument()
            let owner = try #require(coordinator.controllers.first { $0 !== draft })
            await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
            try #require(owner.window?.isKeyWindow == true)
            coordinator.firstRunWindow?.close()
            coordinator.firstRunWindow = nil
            coordinator.scheduleSessionRestore(createsUntitledWhenEmpty: false) { false }
            await coordinator.awaitLaunchRestore()
            let key = try #require(NSApp.keyWindow)
            #expect(key === owner.window)
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: key.windowNumber, context: nil, characters: "a",
                charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
            ))
            key.sendEvent(event)
            #expect(owner.model.activeDocument?.text == "a")
            #expect(draft.model.activeDocument?.text == "unsaved")
            #expect(coordinator.controllerForDocument(url: clean)?.model.activeDocument?.text == "other")
            #expect(coordinator.controllers.count == (twoClean ? 4 : 3))
            #expect(try Data(contentsOf: clean) == Data("other".utf8))
        }
    }
}

extension DocumentWindowSettingsTests {
    @Test func closingTheNewDocumentReleasesTheOlderOpen() async throws {
        let domain = "application-open-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
            .appendingPathComponent("file.md")
        try Data("safe".utf8).write(to: url)
        coordinator.newDocument()
        let host = try #require(coordinator.controllers.first)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(host)]?.value
        let held = FolderSearchGate()
        defer { held.release() }
        coordinator.restoreTask = Task { await held.wait() }
        let request = coordinator.openApplicationDocuments([url])
        try #require(await FolderSearchGate.waitForEntry(held.entered))
        coordinator.newDocument()
        let newer = try #require(coordinator.controllers.first { $0 !== host })
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(newer)]?.value
        newer.close()
        host.window?.makeKeyAndOrderFront(nil)
        try #require(newer.isClosed && host.window?.isKeyWindow == true)
        held.release()
        await request.value
        let target = try #require(coordinator.controllerForDocument(url: url))
        #expect(target.window?.isKeyWindow == true)
        #expect(target.model.activeDocument?.text == "safe")
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func aNewTabDuringWelcomePreservesBothDraftsOnRelaunch(autosave: Bool) async throws {
        try await whileWelcomeIsVisible { coordinator, clean, recovery in
            let previous = try #require(coordinator.launchSession?.tabs.first)
            coordinator.newDocument(addAsTab: true)
            let owner = try #require(coordinator.controllers.first)
            await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
            owner.model.tabStore.updateActiveDocument { $0.edited(text: "new draft") }
            let next = try #require(owner.model.activeDocument)
            try #require(next.text == "new draft")
            await coordinator.cancelAndDrainScheduledSessionSaveForTermination()
            if autosave {
                coordinator.scheduleSaveSession()
                await coordinator.awaitScheduledSessionSaveForTesting()
                await coordinator.awaitScheduledSessionSaveForTesting()
            } else {
                let result = await coordinator.saveSessionForTermination()
                #expect(result.persisted)
            }
            try #require(coordinator.firstRunWindow != nil)
            let session = try #require(coordinator.sessionStore.loadSession())
            #expect(session.tabs.contains { $0.id == previous.id &&
                    $0.documentRecoveryEpoch == previous.documentRecoveryEpoch
            })
            let buffer = RecoveryBuffer(recoveryDirectory: recovery)
            let restored = TabStore(sessionStore: coordinator.sessionStore, recoveryBuffer: buffer)
            await restored.restoreSessionIfNeeded()
            #expect(restored.tabs.filter { $0.id == previous.id && $0.document.text == "unsaved" }.count == 1)
            #expect(restored.tabs.filter { $0.document.recoveryEpoch == next.recoveryEpoch &&
                    $0.document.text == "new draft"
            }.count == 1)
            #expect(restored.tabs.filter { $0.document.fileURL == clean }.count == 1)
            #expect(owner.window?.isKeyWindow == true)
        }
    }

    @Test(arguments: [false, true])
    func earlyMenuOpenReusesTheRecoveredEditor(duringWelcome: Bool) async throws {
        try await whileWelcomeIsVisible { coordinator, _, _ in
            let previous = try #require(coordinator.launchSession?.tabs.first)
            let url = try #require(previous.fileURL)
            if !duringWelcome {
                coordinator.firstRunWindow?.close()
                coordinator.firstRunWindow = nil
                coordinator.scheduleSessionRestore { false }
            }
            await coordinator.openDocument(at: url)
            let target = try #require(coordinator.controllerForDocument(url: url))
            #expect(target.model.activeDocument?.text == "unsaved")
            #expect(target.model.activeDocument?.recoveryEpoch == previous.documentRecoveryEpoch)
            await coordinator.settleLaunchRestoration()
            let matching = coordinator.controllers.filter { $0.model.activeDocument?.fileURL == url }
            #expect(matching.count == 1)
            #expect(matching.first === target)
            #expect(try Data(contentsOf: url) == Data("on disk".utf8))
        }
    }
}

extension LaunchRestoreSettlingTests {
    @Test func closingTheExplicitMenuFileBeforeWelcomeDismissalDoesNotRestoreIt() async throws {
        try await whileWelcomeIsVisible { coordinator, clean, _ in
            await coordinator.openDocument(at: clean)
            let owner = try #require(coordinator.controllerForDocument(url: clean))
            #expect(await coordinator.saveSession())
            let session = try #require(coordinator.sessionStore.loadSession())
            #expect(session.tabs.filter { $0.fileURL == clean }.count == 1)
            owner.window?.animationBehavior = .none
            owner.window?.performClose(nil)
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while !owner.isClosed, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(owner.isClosed && coordinator.controllerForDocument(url: clean) == nil)
            coordinator.firstRunWindow?.close()
            coordinator.firstRunWindow = nil
            coordinator.scheduleSessionRestore { false }
            await coordinator.awaitLaunchRestore()
            #expect(coordinator.controllerForDocument(url: clean) == nil)
            #expect(coordinator.controllers.filter { !$0.isClosed }.count == 1)
            #expect(coordinator.controllers.first?.model.activeDocument?.text == "unsaved")
        }
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func saveAsCannotReplaceAPendingLaunchFile(cleanDeferred: Bool) async throws {
        try await whileWelcomeIsVisible { coordinator, clean, _ in
            let dirty = try #require(coordinator.launchSession?.tabs.first?.fileURL)
            let target = cleanDeferred ? clean : dirty
            let original = try Data(contentsOf: target)
            if cleanDeferred {
                await coordinator.settleLaunchRestoration()
            }
            coordinator.newDocument()
            let owner = try #require(coordinator.controllers.last)
            await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
            owner.model.tabStore.updateActiveDocument { $0.edited(text: "new draft") }
            await coordinator.cancelAndDrainScheduledSessionSaveForTermination()
            let source = try #require(owner.model.activeDocument)
            try #require(source.fileURL == nil && source.text == "new draft")
            await owner.model.saveAs(to: target, expecting: source)
            #expect(try Data(contentsOf: target) == original)
            #expect(owner.model.activeDocument?.fileURL == nil)
            if case .destinationOpenInAnotherWindow = owner.model.lastError {
                // The original record owns this destination until admitted.
            } else {
                Issue.record("Expected the pending launch destination to stay reserved")
            }
            let saved = await coordinator.saveSessionForTermination()
            #expect(saved.persisted)
            let records = try #require(coordinator.sessionStore.loadSession()?.tabs)
            #expect(records.filter { $0.fileURL == target }.count == 1)
            #expect(records.filter { $0.untitledDocumentID == source.id }.count == 1)
        }
    }
}

extension DocumentWindowSettingsTests {
    @Test(arguments: [false, true])
    func updatePromptFollowsRestoreAndEveryStartupOpen(quitting: Bool) async throws {
        let domain = "update-order-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        let order = UpdateLaunchOrder()
        let restore = FolderSearchGate()
        let finder = FolderSearchGate()
        defer { restore.release(); finder.release() }
        var events: [String] = []
        coordinator.restoreTask = Task { @MainActor in
            await restore.wait()
            events.append("restore")
        }
        try #require(await FolderSearchGate.waitForEntry(restore.entered))
        let signal = AsyncStream<Void>.makeStream()
        defer { signal.continuation.finish() }
        let launch = order.schedule(in: coordinator) {
            events.append("consent")
            signal.continuation.yield(())
        }
        try #require(launch != nil)
        #expect(events.isEmpty)
        let open = Task { @MainActor in
            await finder.wait()
            events.append("open")
        }
        let tracked = order.include(open)
        order.quitPending = quitting
        restore.release()
        try #require(await FolderSearchGate.waitForEntry(finder.entered))
        await coordinator.restoreTask?.value
        #expect(events == ["restore"])
        finder.release()
        await tracked.value
        await launch?.value
        if quitting {
            #expect(events == ["restore", "open"])
            let late = FolderSearchGate()
            defer { late.release() }
            order.include(Task { await late.wait() })
            try #require(await FolderSearchGate.waitForEntry(late.entered))
            order.quitPending = false
            #expect(events == ["restore", "open"])
            late.release()
        }
        try #require(await FolderSearchGate.waitForEntry(signal.stream))
        order.schedule(in: coordinator) { events.append("second start") }
        #expect(events == ["restore", "open", "consent"])
    }
}

extension LaunchRestoreSettlingTests {
    @Test func aReplacementOpenedDuringRootLoadingIsAdmittedOnlyOnce() async throws {
        try await whileWelcomeIsVisible { coordinator, clean, _ in
            await coordinator.settleLaunchRestoration()
            let root = clean.deletingLastPathComponent()
            let gate = FolderSearchGate()
            defer { gate.release() }
            coordinator.afterFolderSearchRootRebuild = { await gate.wait() }
            var admitted: [WindowController] = []
            let opening = Task { @MainActor in
                await coordinator.openDocument(
                    at: clean, folderRoot: root, folderAccessURL: root, shouldContinue: { true },
                    admitting: { admitted.append($0); return true }
                )
            }
            try #require(await FolderSearchGate.waitForEntry(gate.entered, timeout: .seconds(5)))
            try Data("replacement".utf8).write(to: clean, options: .atomic)
            await coordinator.openDocument(at: clean)
            let winner = try #require(coordinator.controllerForDocument(url: clean))
            gate.release()
            await opening.value
            #expect(admitted.count == 1)
            #expect(admitted.first === winner)
            #expect(coordinator.controllers.count == 2)
            #expect(winner.model.activeDocument?.text == "replacement")
            #expect(winner.model.folderURL == root.standardizedFileURL)
        }
    }
}
