import AppKit
import FileCore
import Foundation
@testable import MacDown2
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
}
