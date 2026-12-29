import AppKit
import EditorCore
@testable import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    /// Drive the post-Undo and post-Redo states through the real editor and
    /// the controller's document observation. No Quit or manual save intervenes.
    @Test func redoRefreshesThePrimarySelectionInAnAlreadyDirtyDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = try coordinatorWithOneTab(sessions: sessions, directory: directory)
        try await settleInitialMonitoring(of: coordinator)
        let controller = try #require(coordinator.controllers.first)
        let tabID = try #require(controller.model.tabStore.activeTabID)
        let system = try #require(controller.editorStore.existingSystem(for: tabID.uuidString))
        func apply(_ text: String, _ range: NSRange) {
            system.setText(text)
            system.selectionSet = EditorSelectionSet(single: range)
            controller.model.tabStore.updateActiveDocument { $0.edited(text: text) }
            controller.updateTitleAndEditedState()
        }

        apply("he llo", NSRange(location: 2, length: 1))
        await coordinator.awaitScheduledSessionSaveForTesting()
        try #require(sessions.session?.tabs.first?.cursorPosition == 2)
        try #require(sessions.session?.tabs.first?.selectionLength == 1)
        let before = sessions.publicationCount
        apply("hello", NSRange(location: 5, length: 0))
        await coordinator.awaitScheduledSessionSaveForTesting()
        let document = try #require(controller.model.activeDocument)
        #expect(document.state == .dirty)
        let record = try #require(sessions.session?.tabs.first)
        #expect(record.cursorPosition == 5)
        #expect(record.selectionLength == 0)
        #expect(record.documentRecoveryEpoch == document.recoveryEpoch)
        #expect(sessions.publicationCount == before + 1)
        let text = try await document.recoveryBuffer.load(for: document.id, epoch: document.recoveryEpoch)
        #expect(text?.isExactlyEqual(to: "hello") == true)

        controller.updateTitleAndEditedState()
        #expect(coordinator.saveTask == nil)
    }
}

extension SessionViewStateRoundTripTests {
    private func makeDraft(in coordinator: WindowCoordinator) async throws -> WindowController {
        let document = try await FileDocument.create(recoveryBuffer: coordinator.recoveryBuffer)
        let controller = coordinator.makeRestoredController(tab: WorkspaceTab(document: document))
        coordinator.controllers.append(controller)
        return controller
    }

    private func typeDraft(_ text: String, in controller: WindowController, observe: Bool = true) throws {
        let tabID = try #require(controller.model.tabStore.activeTabID)
        let system = try #require(controller.editorStore.existingSystem(for: tabID.uuidString))
        system.setText(text)
        system.selectionSet = EditorSelectionSet(single: NSRange(location: text.utf16.count, length: 0))
        controller.model.tabStore.updateActiveDocument { $0.edited(text: text) }
        if observe {
            controller.updateTitleAndEditedState()
        }
    }

    @Test func typingPreservesTheInitialDeadlineAndOnlySlidesLaterRefreshes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let recovery = RecoveryBuffer(recoveryDirectory: directory)
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
        let controller = try await makeDraft(in: coordinator)
        try typeDraft("A", in: controller)
        let initial = try #require(coordinator.saveTask)
        for count in 2 ... 30 {
            try typeDraft(String(repeating: "A", count: count), in: controller)
        }
        #expect(!initial.isCancelled)
        await initial.value
        #expect(sessions.publicationCount == 1)
        #expect(sessions.session?.tabs.first?.cursorPosition == 30)
        try typeDraft("after", in: controller)
        let edit = try #require(coordinator.saveTask)
        try typeDraft("after typing 🦋", in: controller)
        #expect(edit.isCancelled)
        await coordinator.awaitScheduledSessionSaveForTesting()
        #expect(sessions.publicationCount == 2)
        #expect(sessions.session?.tabs.first?.cursorPosition == "after typing 🦋".utf16.count)
        #expect(coordinator.saveTask == nil)
    }

    @Test func typingDuringTheRecoveryWriteGetsOneCurrentSnapshot() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = makeCoordinator(sessions: sessions, recovery: RecoveryBuffer(recoveryDirectory: directory))
        let controller = try await makeDraft(in: coordinator)
        let gate = FirstCallGate()
        defer { gate.release() }
        coordinator.afterSessionRecoveryPersisted = { await gate.pass() }
        try typeDraft("first", in: controller)
        let first = try #require(coordinator.saveTask)
        try await waitForCondition { gate.entered }
        try typeDraft("second", in: controller)
        try typeDraft("third 🦋", in: controller)
        #expect(!first.isCancelled)
        gate.release()
        await first.value
        #expect(sessions.publicationCount == 0)
        // The initial publication still has not succeeded. Keep this
        // second deadline even if input continues before it fires.
        let followUp = try #require(coordinator.saveTask)
        try typeDraft("fourth 🦋", in: controller)
        #expect(!followUp.isCancelled)
        await coordinator.awaitScheduledSessionSaveForTesting()
        #expect(sessions.publicationCount == 1)
        #expect(sessions.session?.tabs.first?.cursorPosition == "fourth 🦋".utf16.count)
        #expect(coordinator.saveTask == nil)
    }

    @Test func aLateEditObservationDoesNotSupersedeAnExplicitPublication() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = makeCoordinator(sessions: sessions, recovery: RecoveryBuffer(recoveryDirectory: directory))
        let controller = try await makeDraft(in: coordinator)
        try typeDraft("first", in: controller)
        await coordinator.awaitScheduledSessionSaveForTesting()
        var captures = 0
        coordinator.afterSessionRecoveryPersisted = { [weak controller] in
            captures += 1
            controller?.updateTitleAndEditedState()
        }
        try typeDraft("latest", in: controller, observe: false)
        #expect(await coordinator.saveSessionResult(allowingSaveAsPublicationFor: controller.model).persisted)
        #expect(captures == 1)
        #expect(sessions.publicationCount == 2)
        #expect(sessions.session?.tabs.first?.cursorPosition == 6)
        #expect(coordinator.saveTask == nil)
    }

    @Test(arguments: [false, true])
    func aRetainedFirstDeadlineYieldsToAnExplicitWriter(editedDuringSave: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = makeCoordinator(sessions: sessions, recovery: RecoveryBuffer(recoveryDirectory: directory))
        let controller = try await makeDraft(in: coordinator)
        coordinator.afterSessionRecoveryPersisted = { [weak coordinator, weak controller] in
            coordinator?.afterSessionRecoveryPersisted = nil
            guard let controller else { return }
            do { try typeDraft("newer", in: controller) } catch { Issue.record(error) }
        }
        try typeDraft("first", in: controller)
        await coordinator.awaitScheduledSessionSaveForTesting()
        try #require(sessions.publicationCount == 0)
        let followUp = try #require(coordinator.saveTask)
        var captures = 0
        coordinator.afterSessionRecoveryPersisted = { [weak controller] in
            captures += 1
            if editedDuringSave, captures == 1, let controller {
                do { try typeDraft("latest", in: controller) } catch { Issue.record(error) }
            } else if captures == (editedDuringSave ? 2 : 1) {
                // The retained deadline fires during the *last* allowed attempt.
                await followUp.value
            }
        }
        let result = await coordinator.saveSessionResult(allowingSaveAsPublicationFor: controller.model)
        #expect(result.persisted)
        #expect(captures == (editedDuringSave ? 2 : 1))
        #expect(sessions.publicationCount == 1)
        #expect(sessions.session?.tabs.first?.cursorPosition == (editedDuringSave ? 6 : 5))
        #expect(coordinator.saveTask == nil)
    }

    @Test func discardedWindowsCannotScheduleDirtySelectionRefreshes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = makeCoordinator(sessions: sessions, recovery: RecoveryBuffer(recoveryDirectory: directory))
        let controller = try await makeDraft(in: coordinator)
        coordinator.controllers.removeAll()
        try typeDraft("unregistered", in: controller)
        try typeDraft("later", in: controller)
        #expect(coordinator.saveTask == nil)
        controller.windowWillClose(Notification(name: .init("closed")))
        try #require(controller.isClosed)
        await coordinator.cancelAndDrainScheduledSessionSaveForTermination()
        coordinator.controllers = [controller]
        coordinator.requestSessionRefresh(for: controller)
        #expect(coordinator.saveTask == nil)
    }

    @Test(arguments: [false, true])
    func firstWindowsCleanupRetryReleasesTheSecondDraftWithoutAnotherEdit(newDraft: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstRemoval = DispatchSemaphore(value: 1)
        let recovery = RecoveryBuffer(
            recoveryDirectory: directory.appendingPathComponent("Recovery"),
            hooks: RecoveryBufferHooks(beforeRecoveryRemoval: { _ in
                if firstRemoval.wait(timeout: .now()) == .success {
                    throw CocoaError(.fileWriteUnknown)
                }
            })
        )
        let sessions = MemorySessionStore()
        let coordinator = try coordinatorWithOneTab(sessions: sessions, directory: directory, recoveryBuffer: recovery)
        try await settleInitialMonitoring(of: coordinator)
        let first = try #require(coordinator.controllers.first)
        try #require(await coordinator.saveSession())
        let second: WindowController
        if newDraft {
            _ = await first.model.saveWithoutDestinationPrompt()
            try #require(first.model.hasPendingRecoveryCleanup)
            second = try await makeDraft(in: coordinator)
            coordinator.scheduleSaveSession(for: second)
        } else {
            second = try await makeDraft(in: coordinator)
            try typeDraft("before", in: second)
            await coordinator.awaitScheduledSessionSaveForTesting()
            _ = await first.model.saveWithoutDestinationPrompt()
            try #require(first.model.hasPendingRecoveryCleanup)
        }
        let secondID = try #require(second.model.tabStore.activeTabID)
        let before = sessions.publicationCount
        try typeDraft("later", in: second)
        try #require(await second.model.tabStore.saveSession())
        await coordinator.awaitScheduledSessionSaveForTesting()
        #expect(sessions.publicationCount == before)
        #expect(coordinator.saveTask == nil)
        #expect(await !coordinator.saveSessionResult(allowingSaveAsPublicationFor: second.model).persisted)
        await first.model.retryRecoveryCleanup()
        try #require(!first.model.hasPendingRecoveryCleanup)
        try await waitForCondition { sessions.publicationCount > before }
        let record = try #require(sessions.session?.tabs.first { $0.id == secondID })
        #expect(record.cursorPosition == 5)
        #expect(sessions.publicationCount == before + 1)
        #expect(coordinator.saveTask == nil)
        let restored = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
        await restored.restoreSessionIfNeeded()
        let draft = try #require(restored.tabs.first { $0.id == secondID })
        #expect(draft.document.text.isExactlyEqual(to: "later"))
        #expect(draft.document.recoveryEpoch == second.model.activeDocument?.recoveryEpoch)
        #expect(draft.cursorPosition == 5)
    }
}

extension SessionViewStateRoundTripTests {
    @Test(arguments: [false, true], [false, true])
    func undoCanReturnToTheSavedDeletion(saveAs: Bool, whileWriting: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("before.md")
        let destination = saveAs ? directory.appendingPathComponent("after.md") : url
        let original = "## aHeading\r\n"
        try Data(original.utf8).write(to: url)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let coordinator = makeCoordinator(sessions: MemorySessionStore(), recovery: recovery)
        let gate = whileWriting ? IndexWalkGate() : nil
        defer { gate?.release() }
        let store = FileStore(beforePublication: { _ in gate?.blockUntilReleased() })
        let tab = try WorkspaceTab(
            document: FileDocument(fileURL: url, fileStore: store, recoveryBuffer: recovery).load(),
            cursorPosition: 4, selectionLength: 0, previewLayout: .editorOnly
        )
        let mounted = try present(tab, in: coordinator)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let owner = mounted.fixture.controller
        let editor = try #require(owner.editorStore.existingSystem(for: tab.id.uuidString))
        try #require(mounted.window.makeFirstResponder(editor.textView))
        try await settleInitialMonitoring(of: coordinator)
        try #require(editor.selectedRange == NSRange(location: 4, length: 0))
        let manager = editor.undoManager
        try deleteBeforeSave(in: mounted.window, editor: editor)
        try #require(editor.textView.isCoalescingUndo)
        let deleted = try #require(owner.model.activeDocument)
        try #require(deleted.text == "## Heading\r\n")
        try await typeAcrossSave(
            mounted, editor: editor, snapshot: deleted, newURL: saveAs ? destination : nil, gate: gate
        )
        try #require(editor.undoManager === manager)
        try checkSaveHistory(editor, model: owner.model, original: original, saved: deleted.text)
        #expect(try Data(contentsOf: destination) == Data(deleted.text.utf8))
        #expect(try Data(contentsOf: url) == Data((saveAs ? original : deleted.text).utf8))
    }

    private func typeAcrossSave(
        _ mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem,
        snapshot: FileDocument, newURL: URL?, gate: IndexWalkGate?
    ) async throws {
        let owner = mounted.fixture.controller
        let destination = try #require(newURL ?? snapshot.fileURL)
        var phase = "queued"
        let capture = owner.model.onSaveSnapshot
        owner.model.onSaveSnapshot = { id in
            phase = "captured"
            capture?(id)
        }
        defer { owner.model.onSaveSnapshot = capture }
        let saving = Task { @MainActor in
            phase = "started"
            defer { phase += ", returned" }
            if let newURL {
                await owner.model.saveAs(to: newURL, expecting: snapshot)
            } else {
                await owner.saveDocumentFromExplicitOrigin()
            }
        }
        if let gate {
            do {
                let blocked = await gate.waitUntilBlocked()
                let unchanged = owner.model.activeDocument?.mutationGeneration == snapshot.mutationGeneration
                try #require(blocked, "Save \(phase), error \(owner.model.lastError != nil), unchanged \(unchanged)")
                try typeAfterSaveStarted(in: mounted.window, editor: editor)
            } catch {
                gate.release()
                await saving.value
                throw error
            }
            gate.release()
        }
        await saving.value
        try #require(owner.model.activeDocument?.fileURL == destination)
        try #require(try Data(contentsOf: destination) == Data(snapshot.text.utf8))
        if gate == nil {
            try #require(owner.model.activeDocument?.state == .clean)
            try typeAfterSaveStarted(in: mounted.window, editor: editor)
        }
        try #require(owner.model.activeDocument?.state == .dirty)
    }

    private func checkSaveHistory(
        _ editor: EditorTextSystem, model: WorkspaceModel, original: String, saved: String
    ) throws {
        let manager = editor.undoManager
        let typed = "## cHeading\r\n"
        try #require(model.activeDocument?.text == typed)
        #expect(model.activeDocument?.state == .dirty)
        try #require(editor.text == typed)
        // undo() finishes a single open event group before replaying it.
        try #require(manager.groupingLevel <= 1)
        manager.undo()
        try #require(manager.groupingLevel == 0)
        #expect(editor.text == saved)
        #expect(model.activeDocument?.text == saved)
        #expect(model.activeDocument?.state == .clean)
        #expect(editor.selectedRange == NSRange(location: 3, length: 0))
        try #require(manager.canUndo)
        manager.undo()
        #expect(editor.text == original)
        #expect(model.activeDocument?.text == original)
        #expect(model.activeDocument?.state == .dirty)
        #expect(!manager.canUndo)
        manager.redo()
        #expect(editor.text == saved)
        #expect(model.activeDocument?.text == saved)
        #expect(model.activeDocument?.state == .clean)
        try #require(manager.canRedo)
        manager.redo()
        #expect(editor.text == typed)
        #expect(model.activeDocument?.text == typed)
        #expect(model.activeDocument?.state == .dirty)
        #expect(editor.selectedRange == NSRange(location: 4, length: 0))
    }

    /// Isolate the first event from the app test host, which can resume the
    /// test before AppKit finishes an event. End only the group we started.
    private func deleteBeforeSave(in window: NSWindow, editor: EditorTextSystem) throws {
        let manager = editor.undoManager
        try #require(manager.groupsByEvent)
        try #require(manager.groupingLevel == 0)
        manager.groupsByEvent = false
        defer { manager.groupsByEvent = true }
        manager.beginUndoGrouping()
        defer { manager.endUndoGrouping() }
        try sendInput("\u{7f}", code: 51, in: window, editor: editor)
    }

    private func typeAfterSaveStarted(in window: NSWindow, editor: EditorTextSystem) throws {
        // A second explicit group would force a new Undo step even if saving
        // never ended the deletion's typing sequence.
        try #require(editor.undoManager.groupsByEvent)
        try #require(editor.undoManager.groupingLevel == 0)
        #expect(!editor.textView.isCoalescingUndo)
        try sendInput("c", code: 8, in: window, editor: editor)
    }

    private func sendInput(_ text: String, code: UInt16, in window: NSWindow, editor: EditorTextSystem) throws {
        try #require(window.firstResponder === editor.textView)
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
            isARepeat: false, keyCode: code
        ))
        window.sendEvent(event)
    }
}
