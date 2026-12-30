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
        let (owner, window, tab) = try await coordinator.withHeldApplicationOpen([url, url]) {
            coordinator.newDocument(addAsTab: addAsTab, relativeTo: host.window)
            let owner = try #require(coordinator.controllers.first { $0 !== host })
            let window = try #require(owner.window)
            await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
            let tab = try #require(owner.model.tabStore.activeTab)
            try #require(window.isKeyWindow)
            return (owner, window, tab)
        }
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
        let owner = try await coordinator.withHeldApplicationOpen([url], folder: root, restore: {
            if unsavedOnly {
                await coordinator.restoreUnsavedSessionTabs()
            } else {
                await coordinator.restoreSession()
            }
        }, perform: {
            coordinator.newDocument()
            let owner = try #require(coordinator.controllers.first)
            await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
            try #require(owner.window?.isKeyWindow == true)
            return owner
        })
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
    @Test func aFailedSetupDrainsTheOpenBeforeRemovingItsFile() async throws {
        enum Setup: Error { case interrupted }
        let domain = "abandoned-open-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
            .appendingPathComponent("file.md")
        let bytes = Data("original".utf8)
        try bytes.write(to: url)
        let held = try HeldStartupTask()
        coordinator.restoreTask = held.task
        let opening = coordinator.openApplicationDocuments([url])
        do {
            try await whileOpenIsHeld(opening, release: held.release) {
                #expect(coordinator.controllerForDocument(url: url) == nil)
                throw Setup.interrupted
            }
            Issue.record("The interrupted setup must still throw")
        } catch Setup.interrupted {
            #expect(coordinator.controllerForDocument(url: url)?.model.activeDocument?.text == "original")
        }
        // Keep even a broken helper from leaking a request into the next test.
        await opening.value
        #expect(try Data(contentsOf: url) == bytes)
    }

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
        try await coordinator.withHeldApplicationOpen([url]) {
            coordinator.newDocument()
            let newer = try #require(coordinator.controllers.first { $0 !== host })
            await coordinator.pendingNewDocumentTasks[ObjectIdentifier(newer)]?.value
            newer.close()
            host.window?.makeKeyAndOrderFront(nil)
            try #require(newer.isClosed && host.window?.isKeyWindow == true)
        }
        let target = try #require(coordinator.controllerForDocument(url: url))
        #expect(target.window?.isKeyWindow == true)
        #expect(target.model.activeDocument?.text == "safe")
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func aNewTabDuringWelcomePreservesBothDraftsOnRelaunch(autosave: Bool) async throws {
        try await checkWelcomeDrafts(autosave: autosave)
    }

    @Test func aReplacementAutosavePreservesBothWelcomeDrafts() async throws {
        try await checkWelcomeDrafts(autosave: true, replaceDuringWrite: true)
    }

    private func checkWelcomeDrafts(autosave: Bool, replaceDuringWrite: Bool = false) async throws {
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
                try await saveWelcomeDrafts(coordinator, owner: owner, replaceDuringWrite: replaceDuringWrite)
            } else {
                let result = await coordinator.saveSessionForTermination()
                #expect(result.persisted)
            }
            try #require(coordinator.firstRunWindow != nil)
            let session = try #require(coordinator.sessionStore.loadSession())
            #expect(session.tabs.count == 3)
            #expect(session.tabs.filter {
                $0.untitledDocumentID == next.id && $0.documentRecoveryEpoch == next.recoveryEpoch
            }.count == 1)
            #expect(session.tabs.contains { $0.id == previous.id &&
                    $0.documentRecoveryEpoch == previous.documentRecoveryEpoch
            })
            let buffer = RecoveryBuffer(recoveryDirectory: recovery)
            let bytes = try #require(try await buffer.load(for: next.id, epoch: next.recoveryEpoch))
            #expect(bytes.utf8.elementsEqual("new draft".utf8))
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
        var events: [String] = []
        let restore = try HeldStartupTask { events.append("restore") }
        defer { restore.release() }
        let finder = try HeldStartupTask { events.append("open") }
        defer { finder.release() }
        coordinator.restoreTask = restore.task
        let launch = try #require(order.schedule(in: coordinator) { events.append("consent") })
        #expect(events.isEmpty)
        let tracked = order.include(finder.task)
        order.quitPending = quitting
        restore.release()
        await launch.value
        #expect(events == ["restore"])
        finder.release()
        await tracked.value
        if quitting {
            #expect(events == ["restore", "open"])
            let late = try HeldStartupTask()
            let pending = order.include(late.task)
            order.quitPending = false
            #expect(events == ["restore", "open"])
            late.release()
            await pending.value
        }
        #expect(events == ["restore", "open", "consent"])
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
            coordinator.afterFolderSearchRootRebuild = { await gate.wait() }
            var admitted: [WindowController] = []
            let opening = Task { @MainActor in
                await coordinator.openDocument(
                    at: clean, folderRoot: root, folderAccessURL: root, shouldContinue: { true },
                    admitting: { admitted.append($0); return true }
                )
            }
            let winner = try await whileOpenIsHeld(opening, release: { gate.release() }, perform: {
                try #require(await FolderSearchGate.waitForEntry(gate.entered, timeout: .seconds(5)))
                try Data("replacement".utf8).write(to: clean, options: .atomic)
                await coordinator.openDocument(at: clean)
                return try #require(coordinator.controllerForDocument(url: clean))
            })
            #expect(admitted.count == 1)
            #expect(admitted.first === winner)
            #expect(coordinator.controllers.count == 2)
            #expect(winner.model.activeDocument?.text == "replacement")
            #expect(winner.model.folderURL == root.standardizedFileURL)
        }
    }
}
