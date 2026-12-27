@testable import FileCore
import Foundation
import Testing
@testable import Workspace

@MainActor
@Test func sessionKeepsLastGoodPublicationWhenDirtyRecoveryCannotBeVerified() async {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let failure = RecoveryWriteFailure()
    let recovery = RecoveryBuffer(
        recoveryDirectory: directory.appendingPathComponent("Recovery"),
        hooks: RecoveryBufferHooks(beforeMarkerWrite: { _ in try failure.fail() })
    )
    let sessions = FakeSessionStore()
    let original = WorkspaceSession(tabs: [TabRecord(id: UUID())])
    sessions.saveSession(original)
    let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
    store.newTab()
    store.updateActiveDocument { $0.updatingText("draft") }

    #expect(await !(store.saveSession()))

    #expect(sessions.savedSession == original)
    #expect(store.lastPublishedSession == nil)
}

@MainActor
@Test func dirtyRenameRetainsOldIdentityWhenRecoveryMigrationCannotRetireSource() async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let failure = RecoveryWriteFailure()
    let recovery = RecoveryBuffer(
        recoveryDirectory: directory.appendingPathComponent("Recovery"),
        hooks: RecoveryBufferHooks(beforeRecoveryRemoval: { _ in try failure.fail() })
    )
    let oldURL = directory.appendingPathComponent("old.md")
    let newURL = directory.appendingPathComponent("new.md")
    let document = FileDocument(fileURL: oldURL, recoveryBuffer: recovery).updatingText("draft")
    await document.saveRecovery()
    let sessions = FakeSessionStore()
    let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
    store.newTab(document: document)

    #expect(await !(store.documentWasRenamed(from: oldURL, to: newURL)))
    #expect(store.activeDocument?.fileURL == oldURL.standardizedFileURL)
    #expect(try await recovery.load(for: document.id, epoch: document.recoveryEpoch) == "draft")
}

@MainActor
@Test func dirtyRenameUsesTheCoordinatorSessionPublicationBoundaryBeforeAcknowledgement() async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
    let oldURL = directory.appendingPathComponent("old.md")
    let newURL = directory.appendingPathComponent("new.md")
    let document = FileDocument(fileURL: oldURL, recoveryBuffer: recovery).updatingText("draft")
    #expect(await document.persistRecovery())
    let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
    store.newTab(document: document)
    var attempted = false
    store.setRenameSessionPublisher {
        attempted = true
        return false
    }

    #expect(await !store.documentWasRenamed(from: oldURL, to: newURL))
    #expect(attempted)
    #expect(store.activeDocument?.fileURL == newURL.standardizedFileURL)
    #expect(try await recovery.load(for: document.id, epoch: document.recoveryEpoch) == "draft")
}

@Test func migrationRetiresSourceLifetimeBeforeReportingSuccess() async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
    let source = RecoveryLifetimeEpoch.make()
    let destination = RecoveryLifetimeEpoch.make()
    try await recovery.save(content: "old", for: "source", version: 1, epoch: source)

    let outcome = await recovery.migrateWithOutcome(
        from: "source",
        to: "destination",
        content: "captured text",
        version: 2,
        sourceEpoch: source,
        destinationEpoch: destination
    )

    #expect(outcome.isComplete)
    // Until the caller commits a session containing the destination identity,
    // the old session identity must follow this durable redirect on relaunch.
    let beforeAcknowledgement = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
    #expect(try await beforeAcknowledgement.load(for: "source", epoch: source) == "captured text")
    #expect(try await !(recovery.saveCurrentLifetime(
        content: "late",
        for: "source",
        version: 3,
        epoch: source
    )))
    #expect(try await recovery.load(for: "destination", epoch: destination) == "captured text")
    #expect(await recovery.acknowledgeMigration(
        from: "source",
        sourceEpoch: source,
        to: "destination",
        destinationEpoch: destination
    ).isAbsent)
    let afterAcknowledgement = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
    #expect(try await afterAcknowledgement.load(for: "source", epoch: source) == nil)
}

@MainActor
@Test(arguments: [false, true])
func batchRenameRollsBackCompletedRecoveryMigrationsOnLaterFailure(editDuringMove: Bool) async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let failure = FailOnSourceRemoval(invocation: 2)
    let recovery = RecoveryBuffer(
        recoveryDirectory: directory.appendingPathComponent("Recovery"),
        hooks: RecoveryBufferHooks(beforeRecoveryRemoval: { _ in try failure.check() })
    )
    let sessions = FakeSessionStore()
    let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
    let oldFolder = directory.appendingPathComponent("old", isDirectory: true)
    let newFolder = directory.appendingPathComponent("new", isDirectory: true)
    let first = FileDocument(
        fileURL: oldFolder.appendingPathComponent("first.md"),
        recoveryBuffer: recovery
    )
    .updatingText("first draft")
    let second = FileDocument(
        fileURL: oldFolder.appendingPathComponent("second.md"),
        recoveryBuffer: recovery
    )
    .updatingText("second draft")
    await first.saveRecovery()
    await second.saveRecovery()
    store.newTab(document: first)
    store.newTab(document: second)
    let expected = editDuringMove ? "edited during migration" : "first draft"
    let firstTab = try #require(store.tabs.first?.id)
    if editDuringMove {
        store.onRenameRecoveryMigrationCompleted = { _ in
            store.updateDocument(inTab: firstTab) { $0.updatingText(expected) }
        }
    }

    #expect(await !(store.documentWasRenamed(from: oldFolder, to: newFolder)))
    #expect(store.tabs.map { $0.document.fileURL?.deletingLastPathComponent() } == [oldFolder, oldFolder])
    #expect(store.tabs.map(\.document.id) == [first.id, second.id])
    let restoredFirst = try #require(store.tabs.first?.document)
    #expect(restoredFirst.text == expected)
    let restoredSecond = try #require(store.tabs.last?.document)
    #expect(try await recovery.load(for: restoredFirst.id, epoch: restoredFirst.recoveryEpoch) == expected)
    #expect(try await recovery.load(for: restoredSecond.id, epoch: restoredSecond.recoveryEpoch) == "second draft")

    let restoredStore = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
    await restoredStore.restoreSessionIfNeeded()
    #expect(restoredStore.tabs.map { $0.document.fileURL?.deletingLastPathComponent() } == [oldFolder, oldFolder])
    #expect(restoredStore.tabs.map(\.document.text) == [expected, "second draft"])
}

@MainActor
@Test(arguments: [false, true], [0, 1, 2])
func batchRenamePublishesForwardRecoveryWhenReverseMigrationAlsoFails(
    failPublication: Bool, failurePoint: Int
) async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let revokeDuringCheck = failurePoint == 1
    let afterRemoval = failurePoint == 2
    let recovery = limitedMoveRecovery(in: directory, afterRemoval: afterRemoval)
    let sessions = RefusingRenameSession()
    let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
    let oldFolder = directory.appendingPathComponent("old", isDirectory: true)
    let newFolder = directory.appendingPathComponent("new", isDirectory: true)
    func draft(_ name: String) -> FileDocument {
        let url = oldFolder.appendingPathComponent("\(name).md")
        return FileDocument(fileURL: url, recoveryBuffer: recovery).updatingText("\(name) draft")
    }
    let first = draft("first")
    let second = draft("second")
    await first.saveRecovery()
    await second.saveRecovery()
    store.newTab(document: first)
    store.newTab(document: second)

    try #require(await store.saveSession())
    if failPublication {
        sessions.refusing = true
        store.setRenameSessionPublisher { false }
    }
    var checks = 0
    // Revoke only at the final check after verifying the fallback draft.
    let completed = await store.documentWasRenamed(from: oldFolder, to: newFolder) { tab, _ in
        guard tab.document.id == first.id else { return true }
        checks += 1
        return !revokeDuringCheck || checks < 4
    }
    #expect(!completed)
    #expect(!revokeDuringCheck || checks >= 4)
    let expected = [revokeDuringCheck || afterRemoval ? oldFolder : newFolder, oldFolder]
    #expect(store.tabs.map { $0.document.fileURL?.deletingLastPathComponent() } == expected)
    #expect(store.tabs.map(\.document.text) == ["first draft", "second draft"])
    if failPublication {
        try await checkLaterEdit(in: directory, sessions: sessions, first: first)
        return
    }
    if revokeDuringCheck || afterRemoval {
        let refused = newFolder.appendingPathComponent("first.md")
        #expect(try await recovery.load(for: refused.absoluteString) == nil)
    } else {
        #expect(try await recovery.load(for: first.id) == nil)
    }
    let restoredStore = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
    await restoredStore.restoreSessionIfNeeded()
    #expect(restoredStore.tabs.map { $0.document.fileURL?.deletingLastPathComponent() } == expected)
    #expect(restoredStore.tabs.map(\.document.text) == ["first draft", "second draft"])
}

private func limitedMoveRecovery(in directory: URL, afterRemoval: Bool) -> RecoveryBuffer {
    let failure = FailOnSourceRemoval(invocations: afterRemoval ? [2] : [2, 3])
    let removed = FailOnSourceRemoval(invocation: 2)
    let hooks = RecoveryBufferHooks(
        beforeRecoveryRemoval: { _ in try failure.check() },
        afterSourceRemoval: { _ in
            if afterRemoval {
                try removed.check()
            }
        }
    )
    return RecoveryBuffer(
        recoveryDirectory: directory.appendingPathComponent("Recovery"),
        hooks: hooks
    )
}

@MainActor
private func checkLaterEdit(in directory: URL, sessions: RefusingRenameSession, first: FileDocument) async throws {
    let restarted = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
    let saved = try await restarted.load(for: first.id, epoch: first.recoveryEpoch)
    #expect(saved == "first draft")
    sessions.refusing = false
    let fresh = TabStore(sessionStore: sessions, recoveryBuffer: restarted)
    await fresh.restoreSessionIfNeeded()
    let tab = try #require(fresh.tabs.first)
    #expect(tab.document.fileURL == first.fileURL)
    #expect(tab.document.text == "first draft")
    fresh.updateDocument(inTab: tab.id) { $0.updatingText("another edit") }
    #expect(await fresh.saveSession())
    let next = TabStore(sessionStore: sessions, recoveryBuffer: RecoveryBuffer(
        recoveryDirectory: directory.appendingPathComponent("Recovery")
    ))
    await next.restoreSessionIfNeeded()
    #expect(next.tabs.map(\.document.text) == ["another edit", "second draft"])
}

@MainActor
@Test func batchRenameRetainsSuccessfulRollbacksWhenALaterReverseFails() async {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    // The third forward migration fails. Reversing the second succeeds, then
    // reversing the first fails. This is deliberately a three-descendant
    // batch so the mixed result cannot be hidden by all-forward publication.
    let failure = FailOnSourceRemoval(invocations: [3, 5])
    let recovery = RecoveryBuffer(
        recoveryDirectory: directory.appendingPathComponent("Recovery"),
        hooks: RecoveryBufferHooks(beforeRecoveryRemoval: { _ in try failure.check() })
    )
    let sessions = FakeSessionStore()
    let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
    let oldFolder = directory.appendingPathComponent("old", isDirectory: true)
    let newFolder = directory.appendingPathComponent("new", isDirectory: true)
    let documents = ["first", "second", "third"].map { name in
        FileDocument(
            fileURL: oldFolder.appendingPathComponent("\(name).md"),
            recoveryBuffer: recovery
        )
        .updatingText("\(name) draft")
    }
    for document in documents {
        await document.saveRecovery()
        store.newTab(document: document)
    }

    #expect(await !(store.documentWasRenamed(from: oldFolder, to: newFolder)))
    #expect(store.tabs.map { $0.document.fileURL?.deletingLastPathComponent() } == [
        newFolder, oldFolder, oldFolder,
    ])
    #expect(store.tabs.map(\.document.text) == ["first draft", "second draft", "third draft"])

    let restored = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
    await restored.restoreSessionIfNeeded()
    #expect(restored.tabs.map { $0.document.fileURL?.deletingLastPathComponent() } == [
        newFolder, oldFolder, oldFolder,
    ])
    #expect(restored.tabs.map(\.document.text) == ["first draft", "second draft", "third draft"])
}

@MainActor
@Test(arguments: [true, false])
func renameKeepsTheLastDurableRedirectIfTheStandaloneSessionWriteIsRefused(rejectRetry: Bool) async throws {
    let directory = temporaryDirectory()
    defer { cleanup(directory) }
    let root = directory.appendingPathComponent("Recovery")
    let recovery = RecoveryBuffer(recoveryDirectory: root)
    let original = directory.appendingPathComponent("before.md")
    let destination = directory.appendingPathComponent("after.md")
    let store = RefusingRenameSession()
    let workspace = TabStore(sessionStore: store, recoveryBuffer: recovery)
    let document = FileDocument(fileURL: original, recoveryBuffer: recovery).updatingText("preserve\r\ne\u{301}")
    workspace.newTab(document: document)
    try #require(await workspace.saveSession())
    store.refusing = true
    #expect(await !workspace.documentWasRenamed(from: original, to: destination))
    #expect(store.loadSession()?.tabs.first?.fileURL == original)
    let restarted = RecoveryBuffer(recoveryDirectory: root)
    let text = try await restarted.load(for: document.id, epoch: document.recoveryEpoch)
    #expect(text?.isExactlyEqual(to: document.text) == true)
    store.refusing = rejectRetry
    let fresh = TabStore(sessionStore: store, recoveryBuffer: restarted)
    await fresh.restoreSessionIfNeeded()
    let reloaded = try #require(fresh.activeDocument)
    #expect(reloaded.fileURL == original)
    #expect(reloaded.text.isExactlyEqual(to: document.text))
    let edit = "second lifetime\r\n👩🏽‍💻"
    fresh.updateActiveDocument { $0.updatingText(edit) }
    #expect(await fresh.saveSession())
    store.refusing = false
    let next = TabStore(sessionStore: store, recoveryBuffer: RecoveryBuffer(recoveryDirectory: root))
    await next.restoreSessionIfNeeded()
    #expect(next.activeDocument?.fileURL == original)
    #expect(next.activeDocument?.text.isExactlyEqual(to: edit) == true)
}

@MainActor
private final class RefusingRenameSession: WorkspaceSessionStoring {
    private var session: WorkspaceSession?
    var refusing = false

    func loadSession() -> WorkspaceSession? {
        session
    }

    func saveSession(_ session: WorkspaceSession) {
        if !refusing {
            self.session = session
        }
    }
}

private final class RecoveryWriteFailure: @unchecked Sendable {
    private let lock = NSLock()
    private var shouldFail = true

    func fail() throws {
        lock.lock()
        defer { lock.unlock() }
        guard shouldFail else { return }
        shouldFail = false
        throw POSIXError(.EACCES)
    }
}

private final class FailOnSourceRemoval: @unchecked Sendable {
    private let lock = NSLock()
    private let failingInvocations: Set<Int>
    private var invocation = 0

    init(invocation: Int) {
        failingInvocations = [invocation]
    }

    init(invocations: Set<Int>) {
        failingInvocations = invocations
    }

    func check() throws {
        lock.lock()
        defer { lock.unlock() }
        invocation += 1
        guard failingInvocations.contains(invocation) else { return }
        throw POSIXError(.EACCES)
    }
}
