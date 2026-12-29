import FileCore
import Foundation
import Testing
@testable import Workspace

@MainActor
struct WorkspaceRenewedCloseTests {
    @Test(arguments: [false, true])
    func aFailedCloseKeepsTheLastPublishedSessionUsable(editedAfterFailure: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let storage = directory.appendingPathComponent("Recovery")
        let file = directory.appendingPathComponent("Gone.md")
        try Data("before".utf8).write(to: file)
        let buffer = RecoveryBuffer(recoveryDirectory: storage)
        let source = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())

        // The native window's private store is not the coordinator's session.
        let path = directory.appendingPathComponent("canonical.json")
        let canonical = WorkspaceSessionStore(fileURL: path)
        try #require(canonical.saveSessionVerified(store.currentSession()))
        let frozen = try Data(contentsOf: path)
        let old = await buffer.recoveryLocation(for: source.id, epoch: source.recoveryEpoch)
        let marker = old.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
        let failure = await buffer.retireWithOutcome(for: source.id, epoch: source.recoveryEpoch)
        try #require(!failure.isAbsent)
        await model.keepOpenAfterFailedRetirement(source, outcome: failure)
        try FileManager.default.removeItem(at: file)
        let replacement = try #require(model.activeDocument)
        try #require(replacement.recoveryEpoch != source.recoveryEpoch)
        let missing = replacement.markingBackingUnavailable(.missingOrMoved)
        let live = editedAfterFailure ? missing.edited(text: "cafe\u{301} 日本語\r\n") : missing
        store.updateActiveDocument { _ in live }
        try #require(await live.persistRecovery())

        try await restore(canonical, from: storage, expecting: live)
        try FileManager.default.removeItem(at: marker)
        model.setSaveAsSessionPublisher { false }
        await model.retryRecoveryCleanup()
        #expect(model.hasPendingRecoveryCleanup)
        #expect(try Data(contentsOf: path) == frozen)
        try await restore(canonical, from: storage, expecting: live)
        model.setSaveAsSessionPublisher { canonical.saveSessionVerified(store.currentSession()) }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(try await buffer.pendingMigrations().isEmpty)
        #expect(canonical.loadSession()?.tabs.first?.documentRecoveryEpoch == live.recoveryEpoch)
        try await restore(canonical, from: storage, expecting: live)
    }

    private func restore(
        _ canonical: WorkspaceSessionStore, from storage: URL, expecting live: FileDocument
    ) async throws {
        let frozen = try #require(canonical.loadSession())
        let reader = RecoveryBuffer(recoveryDirectory: storage)
        let snapshot = try await SessionRecovery(session: frozen, buffer: reader)
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: reader)
        await store.restoreSessionIfNeeded(using: snapshot)
        #expect(store.activeDocument?.recoveryEpoch == live.recoveryEpoch)
        #expect(store.activeDocument?.state == .dirty)
        #expect(store.activeDocument?.text.utf8.elementsEqual(live.text.utf8) == true)
    }

    @Test func cleanRetryPublishesBeforeTheFirstEditWithoutCreatingARedirect() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let document = try await FileDocument.create(recoveryBuffer: buffer)
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        store.newTab(document: document)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        let old = await buffer.recoveryLocation(for: document.id, epoch: document.recoveryEpoch)
        let marker = old.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
        let failure = await buffer.retireWithOutcome(for: document.id, epoch: document.recoveryEpoch)
        try #require(!failure.isAbsent)
        await model.keepOpenAfterFailedRetirement(document, outcome: failure)
        let live = try #require(model.activeDocument)
        try #require(live.recoveryEpoch != document.recoveryEpoch)
        #expect(!model.canChangeFileIdentity)
        #expect(await !model.finishPriorPublication(for: live))
        #expect(try await buffer.load(for: document.id) == nil)
        try FileManager.default.removeItem(at: marker)
        let canonical = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("canonical.json"))
        model.setSaveAsSessionPublisher { canonical.saveSessionVerified(store.currentSession()) }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup && model.canChangeFileIdentity)
        #expect(canonical.loadSession()?.tabs.first?.documentRecoveryEpoch == live.recoveryEpoch)
        #expect(try await buffer.load(for: document.id) == nil)
        let first = live.edited(text: "first")
        #expect(await first.persistRecovery())
        #expect(try await buffer.pendingMigrations().isEmpty)
        #expect(try await buffer.load(for: document.id, epoch: document.recoveryEpoch) == nil)
        #expect(try await buffer.load(for: live.id, epoch: live.recoveryEpoch) == "first")
    }
}
