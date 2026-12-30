import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import class SwiftUI.NSHostingView
import Testing
import Workspace

/// Round-3 review P2: Discard (or Save) in the close sheet retires the lifetime successfully; text typed while that
/// retire
/// awaits makes `closeAfterRetire` keep the window open, but on the RETIRED lifetime.
@MainActor
struct WindowCloseRetiredLifetimeTests {
    private final class CloseRequestProbe: NSObject, NSWindowDelegate {
        var attempts = 0
        func windowShouldClose(_: NSWindow) -> Bool {
            attempts += 1
            return false
        }
    }

    @Test func anEditDuringASuccessfulCloseRetireLeavesTheWindowRecoverable() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let buffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let store = TabStore(
            sessionStore: WorkspaceSessionStore(fileURL: directory.appendingPathComponent("tabs.json")),
            recoveryBuffer: buffer
        )
        let document = FileDocument(text: "draft", recoveryBuffer: buffer).updatingText("draft")
        store.newTab(document: document)
        let model = WorkspaceModel(tabStore: store)
        let helpers = ExternalFileControllerRecoveryTests()
        let coordinator = try #require(helpers.makeCoordinator(directory: directory, recoveryBuffer: buffer))
        let controller = helpers.makeWindowController(model: model, coordinator: coordinator)
        coordinator.controllers = [controller]
        let closeRequest = CloseRequestProbe()
        let window = try #require(controller.window)
        window.delegate = closeRequest
        defer {
            window.delegate = controller
            coordinator.removeController(controller)
            controller.close()
        }
        #expect(await document.persistRecovery())

        // Discard button: retire succeeds ...
        #expect(await controller.externalFileController.retireRecovery(for: document, resumeCloseOnSuccess: true)
            .isAbsent)
        // ... while the user typed in the gap.
        model.tabStore.updateActiveDocument { $0.updatingText("typed during the retire") }
        await controller.closeAfterRetire(of: document)
        #expect(coordinator.controllers.contains { $0 === controller })
        #expect(closeRequest.attempts == 1, "edited content must request the close flow again")
        #expect(model.activeDocument?.recoveryEpoch != document.recoveryEpoch)
        #expect(window.attachedSheet == nil)

        // The window is open with unsaved text. Its recovery must still be writable.
        let current = try #require(model.activeDocument)
        #expect(await current.persistRecovery(), "open dirty window left on a retired recovery lifetime")
        let result = await coordinator.saveSessionResult(isAutosave: true)
        if case .recoveryFailed = result {
            Issue.record("session autosave fails for every window while this one stays open")
        }
        let relaunched = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        #expect(try await relaunched.load(for: current.id, epoch: current.recoveryEpoch) == "typed during the retire")
    }

    @Test(arguments: [false, true])
    func missingFileAfterCleanRetirementKeepsAWritableTab(markerFailure: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let recovery = directory.appendingPathComponent("Recovery")
        let buffer = RecoveryBuffer(recoveryDirectory: recovery)
        let initial = try await FileDocument.create(text: "row e\u{301}\r\n", recoveryBuffer: buffer)
        let old = await buffer.recoveryLocation(for: initial.id, epoch: initial.recoveryEpoch)
        let marker = old.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
        try FileManager.default.createDirectory(
            at: markerFailure ? marker : recovery,
            withIntermediateDirectories: true
        )
        let store = TabStore(
            sessionStore: WorkspaceSessionStore(fileURL: directory.appendingPathComponent("tabs.json")),
            recoveryBuffer: buffer
        )
        store.newTab(document: initial)
        let model = WorkspaceModel(tabStore: store)
        let helpers = ExternalFileControllerRecoveryTests()
        let coordinator = try #require(helpers.makeCoordinator(directory: directory, recoveryBuffer: buffer))
        let controller = helpers.makeWindowController(model: model, coordinator: coordinator)
        coordinator.controllers = [controller]
        let probe = CloseRequestProbe()
        let window = try #require(controller.window)
        window.delegate = probe
        defer {
            window.delegate = controller
            coordinator.removeController(controller)
            controller.close()
        }
        let external = controller.externalFileController
        let outcome = await external.retireRecovery(for: initial, resumeCloseOnSuccess: true)
        try #require(outcome.isAbsent != markerFailure)
        // Deliver the same observation between retirement and closing the window.
        // No live file monitor can inject a competing result into this ordering.
        let observed = try #require(model.activeDocument)
        external.applyUnavailable(.missingOrMoved, to: observed, model: model)
        await external.drainRecovery()
        if !markerFailure {
            await controller.closeAfterRetire(of: initial)
        }
        #expect(probe.attempts == (markerFailure ? 0 : 1))
        try await verifyRecovery(
            of: controller,
            after: initial,
            marker: markerFailure ? marker : nil,
            directory: recovery
        )
    }

    private func verifyRecovery(
        of controller: WindowController, after original: FileDocument, marker: URL?, directory: URL
    ) async throws {
        let model = controller.model
        let external = controller.externalFileController
        let current = try #require(model.activeDocument)
        #expect(current.id == original.id && current.recoveryEpoch != original.recoveryEpoch)
        #expect(current.text.utf8.elementsEqual(original.text.utf8))
        #expect(current.state == .dirty)
        #expect(external.notice == .unavailable(.missingOrMoved))
        #expect(external.recoveryRetryKind == nil)
        #expect(model.hasPendingRecoveryCleanup == (marker != nil))
        let edited = current.edited(text: "saved after failure 日本語\r\n")
        model.tabStore.updateActiveDocument { _ in edited }
        #expect(await edited.persistRecovery())
        if let marker {
            let restarted = RecoveryBuffer(recoveryDirectory: directory)
            let draft = try await restarted.load(for: original.id, epoch: original.recoveryEpoch)
            #expect(draft?.utf8.elementsEqual(edited.text.utf8) == true)
            try FileManager.default.removeItem(at: marker)
            await model.retryRecoveryCleanup()
            #expect(!model.hasPendingRecoveryCleanup)
        }
        #expect(model.activeDocument?.recoveryEpoch == edited.recoveryEpoch)
        let reader = RecoveryBuffer(recoveryDirectory: directory)
        let copy = try await reader.load(for: edited.id, epoch: edited.recoveryEpoch)
        #expect(copy?.utf8.elementsEqual(edited.text.utf8) == true)
        let old = await reader.recoveryLocation(for: original.id, epoch: original.recoveryEpoch)
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test(arguments: [false, true])
    func twoRenewedTabsPublishTheirOwnLiveSessionInEitherOrder(reverse: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let editors = try [fixture.openDraft("A", clean: true), fixture.openDraft("B", clean: true)]
        // The synchronous fixture uses legacy UUIDs. Its marker would
        // itself imply retirement. Use production managed lifetimes.
        for model in editors {
            let epoch = try await fixture.coordinator.recoveryBuffer.mintRecoveryEpoch()
            model.tabStore.updateActiveDocument { $0.withReplacementRecoveryLifetime(epoch) }
        }
        fixture.sessions.acceptsWrites = true
        try #require(await fixture.coordinator.saveSessionResult().persisted)
        fixture.sessions.acceptsWrites = false
        for model in editors {
            let old = try #require(model.activeDocument)
            let buffer = old.recoveryBuffer
            let url = await buffer.recoveryLocation(for: old.id, epoch: old.recoveryEpoch)
            let marker = url.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
            try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
            let failure = await buffer.retireWithOutcome(for: old.id, epoch: old.recoveryEpoch)
            try #require(!failure.isAbsent)
            await model.keepOpenAfterFailedRetirement(old, outcome: failure)
            try FileManager.default.removeItem(at: marker)
            try #require(model.hasPendingRecoveryCleanup && model.activeDocument?.recoveryEpoch != old.recoveryEpoch)
        }
        let text = "late e\u{301} 🍎\r\n"
        editors[1].tabStore.updateActiveDocument { $0.edited(text: text) }
        let first = editors[reverse ? 1 : 0], other = editors[reverse ? 0 : 1]
        await first.retryRecoveryCleanup()
        #expect(first.hasPendingRecoveryCleanup && other.hasPendingRecoveryCleanup)
        fixture.sessions.acceptsWrites = true
        await first.retryRecoveryCleanup()
        #expect(!first.hasPendingRecoveryCleanup)
        #expect(other.hasPendingRecoveryCleanup)
        await other.retryRecoveryCleanup()
        #expect(!other.hasPendingRecoveryCleanup)
        let saved = try #require(fixture.sessions.loadSession())
        let epochs = saved.tabs.compactMap(\.documentRecoveryEpoch)
        #expect(epochs.count == 2 && Set(epochs) == Set(editors.compactMap { $0.activeDocument?.recoveryEpoch }))
        let storage = fixture.directory.appendingPathComponent("Recovery")
        let fresh = RecoveryBuffer(recoveryDirectory: storage)
        let restored = TabStore(sessionStore: fixture.sessions, recoveryBuffer: fresh)
        await restored.restoreSessionIfNeeded()
        #expect(restored.tabs.count == 2)
        let dirty = restored.tabs.first { $0.document.fileURL == fixture.url("B") }?.document
        #expect(dirty?.text.utf8.elementsEqual(text.utf8) == true)
        #expect(try await fresh.pendingMigrations().isEmpty)
    }

    @Test func afterUseDiskThePendingCloseStillHasAVisibleRetry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("retained.md")
        try Data("saved".utf8).write(to: file)
        let model = try await retainedCleanTab(at: file, in: directory)
        let pending = try await hasVisibleCloseRetry(in: model)
        try #require(pending)

        model.tabStore.updateActiveDocument { $0.edited(text: "my edit") }
        let disk = Data("e\u{301}xternal\r\n".utf8)
        try disk.write(to: file)
        _ = await model.saveWithoutDestinationPrompt()
        let conflict = try #require(model.activeDocument)
        try #require(conflict.state == .conflict)
        let controller = ExternalFileController(
            model: model, editorStore: EditorTextSystemStore(), identity: "use-disk-after-close"
        )
        defer { controller.dispose() }
        let snapshot = try conflict.fileStore.readSnapshot(from: file)
        let result = await controller.applyConflictResolution(
            .useExternal, snapshot: snapshot, document: conflict, model: model
        )
        try #require(result == .applied)
        try #require(controller.notice == .none && model.activeDocument?.state == .clean)
        try #require(!model.canSave && model.saveRequiresWindow && model.hasPendingRecoveryCleanup)
        guard case .unresolvedExternalConflict = model.lastError else {
            Issue.record("The separate conflict report was lost")
            return
        }
        #expect(try await hasVisibleCloseRetry(in: model))
        await model.retryRecoveryCleanup()
        #expect(!model.saveRequiresWindow)
        let visible = try await hasVisibleCloseRetry(in: model)
        #expect(!visible)
        #expect(try Data(contentsOf: file) == disk)
        let reloaded = try #require(model.activeDocument)
        #expect(Data(reloaded.text.utf8) == disk)
    }

    private func retainedCleanTab(at file: URL, in directory: URL) async throws -> WorkspaceModel {
        let buffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let initial = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let store = TabStore(
            sessionStore: WorkspaceSessionStore(fileURL: directory.appendingPathComponent("tabs.json")),
            recoveryBuffer: buffer
        )
        store.newTab(document: initial)
        let model = WorkspaceModel(tabStore: store)
        let old = await buffer.recoveryLocation(for: initial.id, epoch: initial.recoveryEpoch)
        let marker = old.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
        let failure = await buffer.retireWithOutcome(for: initial.id, epoch: initial.recoveryEpoch)
        try #require(!failure.isAbsent)
        await model.keepOpenAfterFailedRetirement(initial, outcome: failure)
        try FileManager.default.removeItem(at: marker)
        model.setSaveAsSessionPublisher { true }
        return model
    }

    private func hasVisibleCloseRetry(in model: WorkspaceModel) async throws -> Bool {
        let host = NSHostingView(rootView: WorkspaceRecoveryRequiredNotice(model: model))
        let frame = NSRect(x: 0, y: 0, width: 850, height: 200)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil; window.close() }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        let bounds = window.convertToScreen(host.convert(host.bounds, to: nil))
        return HeadingNativeHarness.nodes(in: host).compactMap { MountedElement($0) }.contains {
            $0.identifier == "recoveryCleanupRetryButton" && !$0.frame.isEmpty && bounds.intersects($0.frame)
        }
    }
}

extension WindowCloseRetiredLifetimeTests {
    @Test(arguments: [false, true])
    func retiredCloseStillReachesLateEditsFromTheLastPublishedSession(retry: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        _ = try fixture.openDraft("other", clean: true)
        let model = try fixture.openDraft("late", clean: true)
        let buffer = fixture.coordinator.recoveryBuffer
        let epoch = try await buffer.mintRecoveryEpoch()
        model.tabStore.updateActiveDocument { $0.withReplacementRecoveryLifetime(epoch) }
        let old = try #require(model.activeDocument)
        fixture.sessions.acceptsWrites = true
        try #require(await fixture.coordinator.saveSessionResult().persisted)
        let frozen = try #require(fixture.sessions.loadSession())
        try #require(frozen.tabs.contains { $0.documentRecoveryEpoch == epoch })
        fixture.sessions.acceptsWrites = false

        let owner = try #require(fixture.coordinator.controllers.first { $0.model === model })
        let window = try #require(owner.window)
        let probe = CloseRequestProbe()
        window.delegate = probe
        defer { window.delegate = owner }
        let executor = ScriptedRecoveryExecutor()
        let observer = ExternalFileController(
            model: model, editorStore: EditorTextSystemStore(), identity: nil, recoveryExecutor: executor
        )
        defer { observer.dispose() }
        if retry {
            await executor.failNext(.retire)
        }
        let outcome = await observer.retireRecovery(for: old, resumeCloseOnSuccess: true)
        try #require(outcome.isAbsent != retry)
        model.tabStore.updateActiveDocument { $0.edited(text: "while closing") }
        if retry {
            observer.retryRecoveryCleanup()
            await observer.drainRecovery()
        } else {
            await owner.closeAfterRetire(of: old)
        }
        observer.dispose()
        let text = "later e\u{301} 🍎\r\n"
        model.tabStore.updateActiveDocument { $0.edited(text: text) }
        let renewed = try #require(model.activeDocument)
        try #require(renewed.recoveryEpoch != epoch)
        try #require(await renewed.persistRecovery())
        try FileManager.default.removeItem(at: fixture.url("late"))
        try await verifyFrozenSession(fixture, old: old, text: text)
        #expect(model.hasPendingRecoveryCleanup)
        fixture.sessions.acceptsWrites = true
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(fixture.sessions.loadSession()?.tabs
            .contains { $0.documentRecoveryEpoch == renewed.recoveryEpoch } == true)
        #expect(try await buffer.pendingMigrations().isEmpty)
    }

    private func verifyFrozenSession(
        _ fixture: WindowSessionFixture, old: FileDocument, text: String
    ) async throws {
        let snapshot = try #require(fixture.sessions.loadSession())
        try #require(snapshot.tabs.contains { $0.documentRecoveryEpoch == old.recoveryEpoch })
        // Restoring must not acknowledge anything in the still running editor.
        let copy = fixture.directory.appendingPathComponent("Frozen")
        try FileManager.default.copyItem(at: fixture.directory.appendingPathComponent("Recovery"), to: copy)
        let frozen = ToggleSessionStore()
        frozen.acceptsWrites = true
        frozen.saveSession(snapshot)
        let fresh = RecoveryBuffer(recoveryDirectory: copy)
        let recovered = try await fresh.load(for: old.id, epoch: old.recoveryEpoch)
        #expect(recovered?.utf8.elementsEqual(text.utf8) == true)
        let restored = TabStore(sessionStore: frozen, recoveryBuffer: fresh)
        await restored.restoreSessionIfNeeded()
        #expect(restored.tabs.count == 2)
        #expect(restored.tabs.contains { $0.document.text.utf8.elementsEqual(text.utf8) })
    }
}
