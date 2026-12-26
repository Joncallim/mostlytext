import EditorCore
@testable import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

@MainActor
struct ExternalFileControllerMoveRetryTests {
    @Test func editedDocumentRejectsStaleMoveRetryAndRestoresSourceRecovery() async throws {
        let directory = try moveRetryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("source.md"),
            destinationURL = directory.appendingPathComponent("destination.md")
        try "disk".write(to: sourceURL, atomically: true, encoding: .utf8)

        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let source = try FileDocument(fileURL: sourceURL, recoveryBuffer: recovery)
            .load()
            .updatingText("draft before failed move")
        #expect(await source.persistRecovery())

        let sessions = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store)
        let executor = FailFirstMoveMigrationExecutor()
        let controller = ExternalFileController(
            model: model,
            editorStore: EditorTextSystemStore(),
            identity: "stale-move-retry-test",
            recoveryExecutor: executor
        )

        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
        let movedSnapshot = try source.fileStore.readSnapshot(from: destinationURL)
        await controller.applyMove(movedSnapshot, to: source, model: model)
        #expect(controller.recoveryRetryKind == .migrate)

        let edited = source.updatingText("edit after failed move")
        store.updateActiveDocument { _ in edited }
        controller.persistRecovery(for: edited)
        await controller.drainRecovery()
        #expect(try await recovery.load(for: source.id, epoch: source.recoveryEpoch) == edited.text)

        controller.retryRecoveryCleanup()
        await controller.drainRecovery()

        let active = try #require(model.activeDocument)
        #expect(active.id == source.id)
        #expect(active.fileURL == sourceURL.standardizedFileURL)
        #expect(active.text == edited.text)
        expectStaleMoveRetryIsCleared(controller)
        #expect(try await recovery.load(for: source.id, epoch: source.recoveryEpoch) == edited.text)

        // The Retry button has no stale migration left to replay.
        controller.retryRecoveryCleanup()
        await controller.drainRecovery()
        #expect(controller.recoveryRetryKind == nil)
        #expect(controller.notice == .unavailable(.missingOrMoved))

        await expectRestoredMoveRetrySession(
            sessions: sessions,
            recoveryDirectory: directory.appendingPathComponent("Recovery"),
            sourceURL: sourceURL,
            text: edited.text,
            store: store
        )
    }

    @Test func editDuringInitialMoveMigrationRotatesAndPersistsTheCurrentLifetime() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let sourceURL = directory.appendingPathComponent("source.md")
        let destinationURL = directory.appendingPathComponent("destination.md")
        try "disk".write(to: sourceURL, atomically: true, encoding: .utf8)

        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let source = try FileDocument(fileURL: sourceURL, recoveryBuffer: recovery)
            .load()
            .updatingText("draft before move")
        #expect(await source.persistRecovery())

        let sessions = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store)
        let controller = ExternalFileController(
            model: model,
            editorStore: EditorTextSystemStore(),
            identity: "initial-move-race-test"
        )
        controller.onInitialMoveRecoveryPrepared = {
            model.tabStore.updateActiveDocument { $0.updatingText("edit during initial move") }
        }

        try FileManager.default.moveItem(at: sourceURL, to: destinationURL)
        let snapshot = try source.fileStore.readSnapshot(from: destinationURL)
        await controller.applyMove(snapshot, to: source, model: model)

        let current = try #require(model.activeDocument)
        #expect(current.id == source.id)
        #expect(current.fileURL == sourceURL.standardizedFileURL)
        #expect(current.recoveryEpoch != source.recoveryEpoch)
        #expect(current.text == "edit during initial move")
        #expect(try await recovery.load(for: current.id, epoch: current.recoveryEpoch) == current.text)
        #expect(try await recovery.load(for: source.id, epoch: source.recoveryEpoch) != current.text)

        #expect(await store.saveSession())
        let restored = TabStore(sessionStore: sessions, recoveryBuffer: RecoveryBuffer(
            recoveryDirectory: directory.appendingPathComponent("Recovery")
        ))
        await restored.restoreSessionIfNeeded()
        #expect(restored.activeDocument?.recoveryEpoch == current.recoveryEpoch)
        #expect(restored.activeDocument?.text == current.text)
    }

    @Test(arguments: [false, true], [false, true])
    func aMoveRetryCannotRetireANewerDraft(dirty: Bool, duringRetry: Bool) async throws {
        let directory = try moveRetryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.md")
        let destination = directory.appendingPathComponent("moved.md")
        try Data("disk".utf8).write(to: sourceURL)
        let recoveryDirectory = directory.appendingPathComponent("Recovery")
        let recovery = RecoveryBuffer(recoveryDirectory: recoveryDirectory)
        let clean = try FileDocument(fileURL: sourceURL, recoveryBuffer: recovery).load()
        let source = dirty ? clean.edited(text: "old draft") : clean
        let sessions = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store)
        let latest = "new e\u{301}日\r\n"
        let executor = FailFirstMoveMigrationExecutor(failRemoval: !dirty) {
            if duringRetry {
                store.updateActiveDocument { $0.edited(text: latest) }
            }
        }
        let controller = ExternalFileController(model: model, editorStore: EditorTextSystemStore(),
                                                identity: "move-retry", recoveryExecutor: executor)
        defer { controller.dispose() }
        // As in the live window, rebasing the source must update an existing binding.
        // Creating an initial watch here would immediately discover the same move a second time.
        controller.boundURL = sourceURL.standardizedFileURL
        try FileManager.default.moveItem(at: sourceURL, to: destination)
        try Data("external".utf8).write(to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        await controller.applyMove(snapshot, to: source, model: model)
        try #require(controller.recoveryRetryKind == (dirty ? .migrate : .remove))
        if !duringRetry {
            store.updateActiveDocument { $0.edited(text: latest) }
            let edited = try #require(model.activeDocument)
            try #require(await edited.persistRecovery())
        }
        controller.retryRecoveryCleanup()
        await controller.drainRecovery()
        let current = try #require(model.activeDocument)
        #expect(current.text.isExactlyEqual(to: latest))
        #expect(current.id == source.id)
        #expect((current.recoveryEpoch != source.recoveryEpoch) == duringRetry)
        #expect(controller.pendingMove == nil)
        #expect(controller.recoveryRetryKind == nil)
        let copy = try await recovery.load(for: current.id, epoch: current.recoveryEpoch)
        #expect(copy?.isExactlyEqual(to: latest) == true)
        #expect(try Data(contentsOf: destination) == Data("external".utf8))
        await expectRestoredMoveRetrySession(sessions: sessions, recoveryDirectory: recoveryDirectory,
                                             sourceURL: sourceURL, text: latest, store: store)
    }

    @Test func nestedMoveCannotPublishADifferentUnpreparedDestination() async throws {
        let directory = try moveRetryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("source.md")
        let first = directory.appendingPathComponent("first.md")
        let next = directory.appendingPathComponent("unprepared.md")
        try Data("disk".utf8).write(to: sourceURL)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let source = try FileDocument(fileURL: sourceURL, recoveryBuffer: recovery).load()
        let store = TabStore(sessionStore: WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session")),
                             recoveryBuffer: recovery)
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store)
        let executor = FailFirstMoveMigrationExecutor()
        let controller = ExternalFileController(model: model, editorStore: EditorTextSystemStore(),
                                                identity: "nested-move", recoveryExecutor: executor)
        defer { controller.dispose() }
        try FileManager.default.moveItem(at: sourceURL, to: first)
        try FileManager.default.linkItem(at: first, to: next)
        let snapshot = try source.fileStore.readSnapshot(from: first)
        let other = try source.fileStore.readSnapshot(from: next)
        controller.onInitialMoveRecoveryPrepared = {
            controller.onInitialMoveRecoveryPrepared = nil
            await executor.failNextRemoval()
            await controller.applyMove(other, to: source, model: model)
        }
        await controller.applyMove(snapshot, to: source, model: model)
        #expect(model.activeDocument?.fileURL == first.standardizedFileURL)
        #expect(controller.boundURL == first.standardizedFileURL)
        #expect(controller.pendingMove == nil)
        #expect(controller.recoveryRetryKind == nil)
    }

    @Test func failedMarkerAfterMigrationCannotStrandANewerEdit() async throws {
        let directory = try moveRetryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("source.md")
        let moved = directory.appendingPathComponent("moved.md")
        try Data("disk".utf8).write(to: url)
        let recoveryDirectory = directory.appendingPathComponent("Recovery")
        let recovery = RecoveryBuffer(recoveryDirectory: recoveryDirectory, hooks: RecoveryBufferHooks(
            beforeMarkerWrite: { path in
                if path.pathExtension == "retired" {
                    throw CocoaError(.fileWriteNoPermission)
                }
            }
        ))
        let source = try FileDocument(fileURL: url, recoveryBuffer: recovery).load().edited(text: "old draft")
        try #require(await source.persistRecovery())
        let sessions = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let store = TabStore(sessionStore: sessions, recoveryBuffer: recovery)
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store)
        let controller = ExternalFileController(model: model, editorStore: EditorTextSystemStore(),
                                                identity: "marker-failure")
        defer { controller.dispose() }
        controller.boundURL = url.standardizedFileURL
        try FileManager.default.moveItem(at: url, to: moved)
        let snapshot = try source.fileStore.readSnapshot(from: moved)
        await controller.applyMove(snapshot, to: source, model: model)
        try #require(controller.recoveryRetryKind == .migrate)
        let redirects = try await recovery.pendingMigrations()
        try #require(redirects.contains { $0.sourceDocumentID == source.id })
        store.updateActiveDocument { $0.edited(text: "edit after marker failure") }
        controller.retryRecoveryCleanup()
        await controller.drainRecovery()
        let active = try #require(model.activeDocument)
        #expect(active.id == source.id)
        #expect(active.recoveryEpoch != source.recoveryEpoch)
        #expect(controller.recoveryRetryKind == nil)
        #expect(try await recovery.load(for: active.id, epoch: active.recoveryEpoch) == "edit after marker failure")
        #expect(try Data(contentsOf: moved) == Data("disk".utf8))
        await expectRestoredMoveRetrySession(sessions: sessions, recoveryDirectory: recoveryDirectory,
                                             sourceURL: url, text: "edit after marker failure", store: store)
    }
}

private func moveRetryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}

@MainActor
private func expectStaleMoveRetryIsCleared(_ controller: ExternalFileController) {
    #expect(controller.recoveryRetryKind == nil)
    #expect(controller.pendingMove == nil)
    #expect(controller.notice == .unavailable(.missingOrMoved))
}

@MainActor
private func expectRestoredMoveRetrySession(
    sessions: WorkspaceSessionStore,
    recoveryDirectory: URL,
    sourceURL: URL,
    text: String,
    store: TabStore
) async {
    #expect(await store.saveSession())
    let restored = TabStore(
        sessionStore: sessions,
        recoveryBuffer: RecoveryBuffer(recoveryDirectory: recoveryDirectory)
    )
    await restored.restoreSessionIfNeeded()
    #expect(restored.activeDocument?.fileURL == sourceURL.standardizedFileURL)
    #expect(restored.activeDocument?.text == text)
}

actor FailFirstMoveMigrationExecutor: RecoveryActionExecuting {
    private var shouldFailMigration: Bool
    private var shouldFailPersist = false
    private var afterPersist: (@MainActor @Sendable () async -> Void)?
    private var shouldFailRemoval: Bool
    private let afterSuccess: @MainActor @Sendable () -> Void

    init(
        failRemoval: Bool = false, failMigration: Bool = true,
        afterSuccess: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        shouldFailMigration = failMigration
        shouldFailRemoval = failRemoval
        self.afterSuccess = afterSuccess
    }

    func failNextRemoval() {
        shouldFailRemoval = true
    }

    func afterNextPersist(failReturn: Bool, _ action: @escaping @MainActor @Sendable () async -> Void) {
        shouldFailMigration = failReturn
        afterPersist = action
    }

    func failNextPersist() {
        shouldFailPersist = true
    }

    func persist(_ document: FileDocument) async -> Bool {
        if shouldFailPersist {
            shouldFailPersist = false
            return false
        }
        let result = await document.persistRecovery()
        let action = afterPersist
        afterPersist = nil
        await action?()
        return result
    }

    func remove(
        _ buffer: RecoveryBuffer,
        id: String,
        version: UInt,
        epoch: UUID
    ) async -> RecoveryCleanupResult {
        if shouldFailRemoval {
            shouldFailRemoval = false
            return .failed(.removalFailed(URL(fileURLWithPath: id), 5))
        }
        let result = await buffer.removeWithOutcome(for: id, version: version, epoch: epoch)
        if result.isAbsent {
            await afterSuccess()
        }
        return result
    }

    func migrate(
        _ buffer: RecoveryBuffer,
        oldID: String,
        sourceEpoch: UUID,
        document: FileDocument
    ) async -> RecoveryMigrationOutcome {
        if shouldFailMigration {
            shouldFailMigration = false
            return .failed(.removalFailed(URL(fileURLWithPath: oldID), 5))
        }
        let result = await buffer.migrateWithOutcome(
            from: oldID,
            to: document.id,
            content: document.text,
            version: document.mutationGeneration,
            sourceEpoch: sourceEpoch,
            destinationEpoch: document.recoveryEpoch
        )
        if result.isComplete {
            await afterSuccess()
        }
        return result
    }

    func retire(_ buffer: RecoveryBuffer, id: String, epoch: UUID) async -> RecoveryCleanupResult {
        await buffer.retireWithOutcome(for: id, epoch: epoch)
    }
}
