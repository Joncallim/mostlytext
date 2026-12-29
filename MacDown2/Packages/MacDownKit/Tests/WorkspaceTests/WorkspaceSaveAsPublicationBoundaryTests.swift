@testable import FileCore
import Foundation
import os
import Testing
@testable import Workspace

@MainActor
private struct SameFileSaveAs {
    let url: URL
    let recoveryDirectory: URL
    let source: FileDocument
    let model: WorkspaceModel
    let canonical = FakeSessionStore()
    let barrier = SavePublicationBarrier()

    let failMarker = OSAllocatedUnfairLock(initialState: false)
    let failRemoval = OSAllocatedUnfairLock(initialState: false)

    init(directory: URL, holdAutosave: Bool = false) async throws {
        url = directory.appendingPathComponent("source.md")
        recoveryDirectory = directory.appendingPathComponent("Recovery")
        try "disk".write(to: url, atomically: true, encoding: .utf8)
        @Sendable func consume(_ fault: OSAllocatedUnfairLock<Bool>) throws {
            try fault.withLock { armed in
                guard armed else { return }
                armed = false
                throw POSIXError(.EACCES)
            }
        }
        let recovery = RecoveryBuffer(recoveryDirectory: recoveryDirectory, hooks: .init(
            beforeRecoveryRemoval: { [failRemoval] _ in try consume(failRemoval) },
            beforeMarkerWrite: { [failMarker] _ in try consume(failMarker) }
        ))
        let fileStore = FileStore(afterBaselineVerification: { [barrier] _ in barrier.arriveAndWait() })
        let initial = try await FileDocument.create(fileURL: url, fileStore: fileStore, recoveryBuffer: recovery)
        source = try initial.load().updatingText("published")
        try #require(await source.persistRecovery())
        let store = TabStore(sessionStore: NonPublishingSessionStore(), recoveryBuffer: recovery)
        if holdAutosave {
            store.saveTask = Task {}
        }
        store.newTab(document: source)
        canonical.saveSession(store.currentSession())
        let panel = FakeFilePanelProvider()
        panel.nextSaveURL = url
        model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore(), panel: panel)
    }

    func save(lateEdit: Bool, allowSession: Bool, edit: Bool = true) async throws {
        if lateEdit {
            model.onSaveAsRecoveryFinalized = { [weak model] in
                model?.tabStore.updateActiveDocument { $0.updatingText("edited during Save As") }
            }
        }
        setPublication(allowed: allowSession)
        let saveAs = Task { @MainActor in await model.saveAs() }
        #expect(await barrier.waitForFirstPublication())
        if edit, !lateEdit {
            model.tabStore.updateActiveDocument { $0.updatingText("edited during Save As") }
        }
        barrier.allowPublication()
        await saveAs.value
        try #require(!barrier.publicationTimedOut)
    }

    func refuseAgain(autosave: Bool) async throws {
        model.tabStore.updateActiveDocument { $0.updatingText("second draft") }
        if autosave {
            try #require(await model.tabStore.saveSession())
        }
        failMarker.withLock { $0 = true }
        await model.retryRecoveryCleanup()
        try #require(model.hasPendingRecoveryCleanup)
        #expect(model.activeDocument?.text == "second draft")
        let fresh = RecoveryBuffer(recoveryDirectory: recoveryDirectory)
        let draft = try await fresh.load(for: source.id, epoch: source.recoveryEpoch)
        // A separate autosave can advance the old epoch even while ownership is held.
        let expected = autosave ? "second draft" : "published"
        #expect(draft == expected)
        #expect(try FileStore().read(from: url).content == "published")
    }

    func setPublication(allowed: Bool) {
        model.setSaveAsSessionPublisher { [weak model, canonical] in
            guard allowed, let model else { return false }
            return canonical.saveSessionVerified(model.tabStore.currentSession())
        }
    }
}

@MainActor
@Test(arguments: [false, true])
func frozenSessionRestoresDraftAfterSavingToTheSameFile(lateEdit: Bool) async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let fixture = try await SameFileSaveAs(directory: directory)
    try await fixture.save(lateEdit: lateEdit, allowSession: false)
    let source = fixture.source
    try #require(fixture.model.hasPendingRecoveryCleanup)
    let adopted = try #require(fixture.model.activeDocument)
    #expect(adopted.recoveryEpoch != source.recoveryEpoch)
    #expect(try FileStore().read(from: fixture.url).content == "published")
    let fresh = RecoveryBuffer(recoveryDirectory: fixture.recoveryDirectory)
    #expect(try await fresh.load(for: source.id, epoch: source.recoveryEpoch) == "edited during Save As")
    let restored = TabStore(sessionStore: fixture.canonical, recoveryBuffer: fresh)
    await restored.restoreSessionIfNeeded()
    let live = try #require(restored.activeDocument)
    #expect(live.text == "edited during Save As")
    #expect(live.recoveryEpoch == adopted.recoveryEpoch)
    #expect(live.state != .clean)
    let edited = live.updatingText("after restart")
    #expect(await edited.persistRecovery())
    #expect(try await fresh.load(for: adopted.id, epoch: adopted.recoveryEpoch) == "after restart")
    #expect(try FileStore().read(from: fixture.url).content == "published")
}

@MainActor
@Test(arguments: [false, true])
func savingAsTheSamePathPreservesANewerDraftAcrossRestart(failSession: Bool) async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let fixture = try await SameFileSaveAs(directory: directory)
    try await fixture.save(lateEdit: false, allowSession: !failSession)
    let model = fixture.model
    if failSession {
        try #require(model.hasPendingRecoveryCleanup)
        model.tabStore.updateActiveDocument { $0.updatingText("edited after session failure") }
        fixture.setPublication(allowed: true)
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        await model.retryRecoveryCleanup()
    }
    let replacement = try #require(model.activeDocument)
    #expect(replacement.id == fixture.source.id)
    #expect(replacement.recoveryEpoch != fixture.source.recoveryEpoch)
    #expect(replacement.state == .dirty)
    #expect(!model.hasPendingRecoveryCleanup)
    #expect(model.lastError == nil)
    #expect(try FileStore().read(from: fixture.url).content == "published")
    let fresh = RecoveryBuffer(recoveryDirectory: fixture.recoveryDirectory)
    #expect(try await fresh.load(for: replacement.id, epoch: replacement.recoveryEpoch) == replacement.text)
    #expect(try await fresh.load(for: fixture.source.id, epoch: fixture.source.recoveryEpoch) == nil)
    let restored = TabStore(sessionStore: fixture.canonical, recoveryBuffer: fresh)
    await restored.restoreSessionIfNeeded()
    let expected = failSession ? "edited after session failure" : "edited during Save As"
    #expect(replacement.text == expected)
    #expect(restored.activeDocument?.text == expected)
    #expect(restored.activeDocument?.state == .dirty)
}

@MainActor
@Test(arguments: ["no interruption", "ownership", "repeated ownership", "autosaved ownership", "removal"])
func revertingToThePublishedBytesRetiresOnlyTheInterveningDraft(failure: String) async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let fixture = try await SameFileSaveAs(directory: directory, holdAutosave: true)
    let model = fixture.model
    if failure.hasSuffix("ownership") {
        fixture.failMarker.withLock { $0 = true }
    } else {
        model.onSaveAsRecoveryFinalized = { [weak model, fail = fixture.failRemoval] in
            if failure == "removal" {
                fail.withLock { $0 = true }
            }
            model?.tabStore.updateActiveDocument { $0.updatingText("published") }
        }
    }
    try await fixture.save(lateEdit: false, allowSession: true)
    if failure != "no interruption" {
        try #require(model.hasPendingRecoveryCleanup)
        if failure == "repeated ownership" || failure == "autosaved ownership" {
            try await fixture.refuseAgain(autosave: failure == "autosaved ownership")
        }
        if failure.hasSuffix("ownership") {
            model.tabStore.updateActiveDocument { $0.updatingText("published") }
        }
        await model.retryRecoveryCleanup()
    }
    #expect(!model.hasPendingRecoveryCleanup)
    let adopted = try #require(model.activeDocument)
    #expect(adopted.state == .clean)
    #expect(adopted.text == "published")
    #expect(adopted.recoveryEpoch != fixture.source.recoveryEpoch)
    try #require(adopted.mutationGeneration > 0)
    #expect(try await !(adopted.recoveryBuffer.saveCurrentLifetime(
        content: "edited during Save As", for: adopted.id,
        version: adopted.mutationGeneration - 1, epoch: adopted.recoveryEpoch
    )))
    #expect(try await adopted.recoveryBuffer.load(for: adopted.id, epoch: adopted.recoveryEpoch) == nil)
    let fresh = RecoveryBuffer(recoveryDirectory: fixture.recoveryDirectory)
    let reopened = TabStore(sessionStore: fixture.canonical, recoveryBuffer: fresh)
    await reopened.restoreSessionIfNeeded()
    #expect(reopened.activeDocument?.text == "published")
    #expect(reopened.activeDocument?.state == .clean)
    #expect(reopened.activeDocument?.recoveryEpoch == adopted.recoveryEpoch)
    #expect(try FileStore().read(from: fixture.url).content == "published")
}

@MainActor
@Test func cleanHandoffProtectsTheFirstEditUntilSessionPublication() async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let fixture = try await SameFileSaveAs(directory: directory)
    try await fixture.save(lateEdit: false, allowSession: false, edit: false)
    let model = fixture.model
    try #require(model.hasPendingRecoveryCleanup)
    let saved = try #require(model.activeDocument)
    try #require(saved.state == .clean)
    #expect(saved.recoveryEpoch != fixture.source.recoveryEpoch)
    let clean = RecoveryBuffer(recoveryDirectory: fixture.recoveryDirectory)
    #expect(try await clean.load(for: saved.id, epoch: fixture.source.recoveryEpoch) == nil)
    model.tabStore.updateActiveDocument { $0.updatingText("first edit after a clean Save As") }
    _ = await model.tabStore.saveSession()
    let fresh = RecoveryBuffer(recoveryDirectory: fixture.recoveryDirectory)
    let reopened = TabStore(sessionStore: fixture.canonical, recoveryBuffer: fresh)
    await reopened.restoreSessionIfNeeded()
    #expect(reopened.activeDocument?.text == "first edit after a clean Save As")
    #expect(reopened.activeDocument?.recoveryEpoch == saved.recoveryEpoch)
    fixture.setPublication(allowed: true)
    await model.retryRecoveryCleanup()
    #expect(!model.hasPendingRecoveryCleanup)
    #expect(model.activeDocument?.recoveryEpoch == saved.recoveryEpoch)
    #expect(try FileStore().read(from: fixture.url).content == "published")
}

@MainActor
@Test func acknowledgementFailurePreservesThePublishedEpochAfterTyping() async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let fixture = try await SameFileSaveAs(directory: directory)
    let model = fixture.model
    model.onSaveAsDestinationSessionPublished = { [failMarker = fixture.failMarker] _, _ in
        failMarker.withLock { $0 = true }
    }
    try await fixture.save(lateEdit: false, allowSession: true)
    try #require(model.pendingRecoveryCleanupActions.first?.kind == .acknowledgeMigration)
    let saved = try #require(model.activeDocument)
    model.tabStore.updateActiveDocument { $0.updatingText("edited after acknowledgement failed") }
    await model.retryRecoveryCleanup()
    #expect(!model.hasPendingRecoveryCleanup)
    #expect(model.activeDocument?.recoveryEpoch == saved.recoveryEpoch)
    let fresh = RecoveryBuffer(recoveryDirectory: fixture.recoveryDirectory)
    let reopened = TabStore(sessionStore: fixture.canonical, recoveryBuffer: fresh)
    await reopened.restoreSessionIfNeeded()
    #expect(reopened.activeDocument?.text == "edited after acknowledgement failed")
    #expect(reopened.activeDocument?.recoveryEpoch == saved.recoveryEpoch)
    #expect(try FileStore().read(from: fixture.url).content == "published")
}

@MainActor
@Test func cleanupAfterRepeatedSessionAndRemovalFailuresEventuallyFinishes() async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let fixture = try await SameFileSaveAs(directory: directory)
    try await fixture.save(lateEdit: false, allowSession: false)
    let model = fixture.model
    try #require(model.hasPendingRecoveryCleanup)
    fixture.setPublication(allowed: true)
    fixture.failRemoval.withLock { $0 = true }
    await model.retryRecoveryCleanup()
    try #require(model.hasPendingRecoveryCleanup)
    let saved = try #require(model.activeDocument)
    model.tabStore.updateActiveDocument { $0.updatingText("late edit before removal retry") }
    _ = await model.tabStore.saveSession()
    await model.retryRecoveryCleanup()
    #expect(!model.hasPendingRecoveryCleanup)
    #expect(model.lastError == nil)
    let fresh = RecoveryBuffer(recoveryDirectory: fixture.recoveryDirectory)
    let reopened = TabStore(sessionStore: fixture.canonical, recoveryBuffer: fresh)
    await reopened.restoreSessionIfNeeded()
    #expect(reopened.activeDocument?.text == "late edit before removal retry")
    #expect(reopened.activeDocument?.recoveryEpoch == saved.recoveryEpoch)
    #expect(try FileStore().read(from: fixture.url).content == "published")
}

@MainActor
@Test func restartingWithAPublishedSuccessorRetiresOnlyTheSupersededSnapshot() async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let fixture = try await SameFileSaveAs(directory: directory)
    try await fixture.save(lateEdit: false, allowSession: false)
    let saved = try #require(fixture.model.activeDocument)
    let previous = fixture.source
    let oldFile = await previous.recoveryBuffer.recoveryLocation(for: previous.id, epoch: previous.recoveryEpoch)
    try #require(FileManager.default.fileExists(atPath: oldFile.path))
    try #require(fixture.canonical.saveSessionVerified(fixture.model.tabStore.currentSession()))
    let fresh = RecoveryBuffer(recoveryDirectory: fixture.recoveryDirectory)
    let reopened = TabStore(sessionStore: fixture.canonical, recoveryBuffer: fresh)
    await reopened.restoreSessionIfNeeded()
    #expect(reopened.activeDocument?.recoveryEpoch == saved.recoveryEpoch)
    #expect(!FileManager.default.fileExists(atPath: oldFile.path))
    #expect(try await fresh.load(for: previous.id, epoch: previous.recoveryEpoch) == nil)
    #expect(try await fresh.load(for: saved.id, epoch: saved.recoveryEpoch) == "edited during Save As")
}

@MainActor
@Test func dirtySaveAsKeepsRedirectUntilItsCanonicalSessionIsVerified() async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let sourceURL = directory.appendingPathComponent("source.md")
    let destinationURL = directory.appendingPathComponent("destination.md")
    try "disk".write(to: sourceURL, atomically: true, encoding: .utf8)

    let recoveryDirectory = directory.appendingPathComponent("Recovery")
    let recovery = RecoveryBuffer(recoveryDirectory: recoveryDirectory)
    let barrier = SaveAsBoundaryBarrier()
    let fileStore = FileStore(afterBaselineVerification: { _ in barrier.arriveAndWait() })
    let initial = try await FileDocument.create(
        fileURL: sourceURL,
        fileStore: fileStore,
        recoveryBuffer: recovery
    )
    let source = try initial.load().updatingText("draft")
    #expect(await source.persistRecovery())

    let local = NonPublishingSessionStore()
    let canonical = FakeSessionStore()
    let store = TabStore(sessionStore: local, recoveryBuffer: recovery)
    store.newTab(document: source)
    canonical.saveSession(store.currentSession())

    let panel = FakeFilePanelProvider()
    panel.nextSaveURL = destinationURL
    let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore(), panel: panel)
    let probe = SaveAsPublicationProbe()
    model.setSaveAsSessionPublisher {
        canonical.saveSessionVerified(store.currentSession())
    }
    model.onSaveAsDestinationSessionPublished = { source, _ in
        #expect(model.isSavingActiveDocument, "migration acknowledgement still belongs to Save As")
        probe.publishedSession = canonical.loadSession()
        let relaunched = RecoveryBuffer(recoveryDirectory: recoveryDirectory)
        probe.sourceRedirectText = try? await relaunched.load(for: source.id, epoch: source.recoveryEpoch)
    }

    let saveAs = Task { @MainActor in await model.saveAs() }
    #expect(await barrier.waitForPublication())
    model.tabStore.updateActiveDocument { $0.updatingText("edited during Save As") }
    barrier.allowPublication()
    await saveAs.value

    #expect(probe.publishedSession?.tabs.first?.fileURL == destinationURL.standardizedFileURL)
    #expect(probe.sourceRedirectText == "edited during Save As")

    let relaunchedRecovery = RecoveryBuffer(recoveryDirectory: recoveryDirectory)
    #expect(try await relaunchedRecovery.load(for: source.id, epoch: source.recoveryEpoch) == nil)
    let restored = TabStore(sessionStore: canonical, recoveryBuffer: relaunchedRecovery)
    await restored.restoreSessionIfNeeded()
    #expect(restored.activeDocument?.fileURL == destinationURL.standardizedFileURL)
    #expect(restored.activeDocument?.text == "edited during Save As")
}

@MainActor
private final class NonPublishingSessionStore: WorkspaceSessionStoring {
    func loadSession() -> WorkspaceSession? {
        nil
    }

    func saveSession(_: WorkspaceSession) {}
}

@MainActor
private final class SaveAsPublicationProbe {
    var publishedSession: WorkspaceSession?
    var sourceRedirectText: String?
}

private final class SaveAsBoundaryBarrier: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var arrived = false
    private var waiter: CheckedContinuation<Bool, Never>?

    func arriveAndWait() {
        lock.lock()
        arrived = true
        let waiter = waiter
        self.waiter = nil
        lock.unlock()
        waiter?.resume(returning: true)
        _ = semaphore.wait(timeout: .now() + 3)
    }

    func waitForPublication() async -> Bool {
        await withCheckedContinuation { continuation in
            lock.lock()
            if arrived {
                lock.unlock()
                continuation.resume(returning: true)
            } else {
                waiter = continuation
                lock.unlock()
            }
        }
    }

    func allowPublication() {
        semaphore.signal()
    }
}
