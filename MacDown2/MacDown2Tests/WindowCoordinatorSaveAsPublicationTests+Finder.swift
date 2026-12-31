import AppKit
import FileCore
import FileTree
@testable import MacDown2
import Testing
@testable import Workspace

extension WindowCoordinatorSaveAsPublicationTests {
    @Test(arguments: [false, true])
    func aWindowRemovedDuringMovePublicationCannotAcknowledgeTheRedirect(
        deadlineDuringWrite: Bool
    ) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        let source = try #require(model.activeDocument)
        fixture.sessions.acceptsWrites = true
        try #require(await fixture.coordinator.saveSession())
        let owner = try #require(fixture.coordinator.controllers.first)
        defer { owner.close() }
        fixture.coordinator.afterSessionRecoveryPersisted = { [weak coordinator = fixture.coordinator] in
            coordinator?.afterSessionRecoveryPersisted = nil
            // A timer expiring here yields to the explicit move.
            if deadlineDuringWrite, let coordinator, coordinator.editRefresh.explicitWriters > 0 {
                await coordinator.awaitScheduledSessionSaveForTesting()
            }
            coordinator?.controllers.removeAll()
        }
        try await fixture.move(model, to: fixture.url("B"))
        #expect(fixture.coordinator.controllers.isEmpty)
        await fixture.coordinator.awaitScheduledSessionSaveForTesting()
        #expect(fixture.sessions.emptyWrites == 0)
        let redirects = try await source.recoveryBuffer.pendingMigrations()
        #expect(redirects.contains { $0.sourceDocumentID == source.id })
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == source.fileURL)
        try await fixture.expectRestoredDraft(WindowSessionFixture.draft)
    }

    @Test func quitWaitsForTheObservationDeferredBySaveAs() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let owner = try await fixture.openForFinderMove(clean: true)
        let coordinator = fixture.coordinator
        let observer = owner.externalFileController
        let model = owner.model
        let source = try #require(model.activeDocument)
        let intermediate = fixture.url("B")
        let final = fixture.url("C")
        var observed: FileSnapshot?
        coordinator.afterSessionRecoveryPersisted = {
            guard let active = model.activeDocument, active.fileURL == intermediate else { return }
            coordinator.afterSessionRecoveryPersisted = nil
            observer.synchronize(with: active)
            await observer.bindTask?.value
            await observer.monitor.cancel()
            do {
                try FileManager.default.moveItem(at: intermediate, to: final)
                let snapshot = try active.fileStore.readSnapshot(from: final)
                observed = snapshot
                await observer.applyMove(snapshot, to: active, model: model)
                #expect(model.activeDocument?.fileURL == intermediate)
                #expect(observer.deferredMoveGeneration == observer.lifecycleGeneration)
            } catch {
                Issue.record(error)
            }
        }
        defer { coordinator.afterSessionRecoveryPersisted = nil }
        await model.saveAs(to: intermediate, expecting: source)
        let snapshot = try #require(observed)
        try #require(model.canChangeFileIdentity)
        observer.refreshDeferredMove(in: model)
        let early = await coordinator.saveSessionForTermination()
        #expect(!early.persisted)
        if early.persisted {
            await fixture.expectFinderRestart(clean: true, at: "C")
        }
        let current = try #require(model.activeDocument)
        await observer.applyMove(snapshot, to: current, model: model)
        try #require(await coordinator.saveSessionForTermination().persisted)
        await fixture.expectFinderRestart(clean: true, at: "C")
        #expect(try Data(contentsOf: final) == Data("disk".utf8))
    }

    @Test(arguments: [false, true])
    func quitRetryCannotFollowAStaleFinderSnapshot(reuseName: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let executor = FailFirstMoveMigrationExecutor(failRemoval: true)
        let owner = try await fixture.openForFinderMove(clean: true, executor: executor)
        let observer = owner.externalFileController
        let coordinator = fixture.coordinator
        let source = try #require(owner.model.activeDocument)
        let first = fixture.url("B")
        let final = fixture.url("C")
        let resume = AsyncStream<Void>.makeStream()
        defer { resume.continuation.finish() }
        observer.beforeInitialMonitorBind = { for await _ in resume.stream {} }
        try FileManager.default.moveItem(at: fixture.url("A"), to: first)
        let initial = try source.fileStore.readSnapshot(from: first)
        await observer.applyMove(initial, to: source, model: owner.model)
        guard case let .pendingRecoveryCleanup(target) = await coordinator.saveSessionForTermination() else {
            Issue.record("Missing recovery request")
            return
        }
        let retry = coordinator.terminationRecoveryRetry(for: target)
        try FileManager.default.moveItem(at: first, to: final)
        if reuseName {
            try Data("unrelated".utf8).write(to: first)
        }
        let current = try source.fileStore.readSnapshot(from: final)
        await observer.applyMove(current, to: source, model: owner.model)
        await retry()
        #expect(owner.model.activeDocument?.fileURL != first)
        let result = await coordinator.saveSessionForTermination()
        if !result.persisted {
            let live = try #require(owner.model.activeDocument)
            await observer.applyMove(current, to: live, model: owner.model)
            try #require(await coordinator.saveSessionForTermination().persisted)
        }
        await fixture.expectFinderRestart(clean: true, at: "C")
        #expect(try Data(contentsOf: final) == Data("disk".utf8))
        if reuseName {
            #expect(try Data(contentsOf: first) == Data("unrelated".utf8))
        }
    }
}

extension WindowCoordinatorSaveAsPublicationTests {
    @Test(arguments: [false, true], [false, true])
    func liveFinderRefreshFollowsTheSecondMove(clean: Bool, reuseName: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let executor = FailFirstMoveMigrationExecutor(failRemoval: clean)
        let owner = try await fixture.openForFinderMove(clean: clean, executor: executor, live: true)
        let coordinator = fixture.coordinator
        let observer = owner.externalFileController
        let first = fixture.url("B")
        let final = fixture.url("C")
        let waiting = ExternalSourceFidelityTests()

        // The actual watcher must deliver both moves. No synthetic callback
        // or explicit file refresh should be needed, even for the dirty case.
        try FileManager.default.moveItem(at: fixture.url("A"), to: first)
        try await waiting.waitUntil("initial recovery refusal") {
            observer.pendingMoveRetryEpoch != nil && !observer.isPreparingObservedMove
        }
        guard case let .pendingRecoveryCleanup(target) = await coordinator.saveSessionForTermination() else {
            Issue.record("Lost the Finder recovery retry")
            return
        }
        let retry = coordinator.terminationRecoveryRetry(for: target)
        try FileManager.default.moveItem(at: first, to: final)
        if reuseName {
            try Data("unrelated".utf8).write(to: first)
        }
        await retry()
        try await waiting.waitUntil("automatic move after Retry", timeout: .seconds(8)) {
            owner.model.activeDocument?.fileURL == final && observer.pendingMove == nil
                && fixture.sessions.loadSession()?.tabs.first?.fileURL == final
        }
        await observer.bindTask?.value
        try #require(await coordinator.saveSessionForTermination().persisted)
        await fixture.expectFinderRestart(clean: clean, at: "C")
        #expect(try Data(contentsOf: final) == Data("disk".utf8))
        #expect(!FileManager.default.fileExists(atPath: fixture.url("A").path))
        if reuseName {
            #expect(try Data(contentsOf: first) == Data("unrelated".utf8))
        }
    }

    @Test func losingThePreparedCleanDestinationKeepsTheOnlyCopy() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let owner = try await fixture.openForFinderMove(clean: true)
        let model = owner.model
        let source = try #require(model.activeDocument)
        let observer = owner.externalFileController
        let destination = fixture.url("B")
        try FileManager.default.moveItem(at: fixture.url("A"), to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        observer.onInitialMoveRecoveryPrepared = {
            do {
                try FileManager.default.removeItem(at: destination)
            } catch {
                Issue.record(error)
            }
        }
        await observer.applyMove(snapshot, to: source, model: model)
        observer.onInitialMoveRecoveryPrepared = nil
        try #require(model.activeDocument?.id == source.id)
        observer.handle(.missing(fixture.url("A")))
        try await ExternalSourceFidelityTests().waitUntil("missing source protected as a draft") {
            model.activeDocument?.state == .dirty
        }
        await observer.drainRecovery()
        let current = try #require(model.activeDocument)
        let draft = try await current.recoveryBuffer.load(for: current.id, epoch: current.recoveryEpoch)
        #expect(draft == "disk")
        #expect(current.text == "disk")
        let first = await fixture.coordinator.saveSessionForTermination()
        #expect(first.persisted)
        let second = await fixture.coordinator.saveSessionForTermination()
        #expect(second.persisted)
        if second.persisted {
            await fixture.expectFinderRestart(clean: true, at: "A")
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.url("A").path))
    }

    @Test(arguments: [false, true])
    func thePreparedDirtyMoveDoesNotLockItsFirstDestination(moveAgain: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let owner = try await fixture.openForFinderMove(clean: false)
        let model = owner.model
        let observer = owner.externalFileController
        let source = try #require(model.activeDocument)
        let first = fixture.url("B")
        let next = fixture.url("C")
        let manager = FileManager.default
        try manager.moveItem(at: fixture.url("A"), to: first)
        let snapshot = try source.fileStore.readSnapshot(from: first)
        observer.onInitialMoveRecoveryPrepared = {
            observer.onInitialMoveRecoveryPrepared = nil
            do {
                if moveAgain {
                    try manager.moveItem(at: first, to: next)
                } else {
                    let date = Date(timeIntervalSince1970: 1_700_000_000)
                    try manager.setAttributes([.modificationDate: date], ofItemAtPath: first.path)
                }
            } catch {
                Issue.record(error)
            }
        }
        await observer.applyMove(snapshot, to: source, model: model)
        for target in moveAgain ? [next, first] : [first] {
            let live = try #require(model.activeDocument)
            await observer.bindTask?.value
            await observer.monitor.cancel()
            if target == first, moveAgain {
                try manager.moveItem(at: next, to: first)
            }
            if live.fileURL != target {
                let current = try source.fileStore.readSnapshot(from: target)
                await observer.applyMove(current, to: live, model: model)
            }
            observer.retryRecoveryCleanup()
            await observer.drainRecovery()
            #expect(observer.recoveryRetryKind == nil)
            #expect(model.activeDocument?.fileURL == target)
            #expect(model.activeDocument?.text.isExactlyEqual(to: WindowSessionFixture.draft) == true)
            #expect(try Data(contentsOf: target) == Data("disk".utf8))
            #expect(await fixture.coordinator.saveSessionForTermination().persisted)
        }
        await fixture.expectFinderRestart(clean: false)
    }

    enum Interruption: CaseIterable {
        case edit, failReturn, failPersist, returnedClean, refuseCleanSession

        var returnsClean: Bool {
            self == .returnedClean || self == .refuseCleanSession
        }
    }

    @Test(arguments: Interruption.allCases)
    func retryUsesTheLatestDraftAfterAnInterruptedReturn(_ interruption: Interruption) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let executor = FailFirstMoveMigrationExecutor(failMigration: false)
        let owner = try await fixture.openForFinderMove(clean: false, executor: executor)
        let observer = owner.externalFileController
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.url("B")
        let latest = interruption == .edit ? source.text + "edited again\r\n" : source.text
        try FileManager.default.moveItem(at: fixture.url("A"), to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        fixture.sessions.acceptsWrites = false
        observer.onInitialMoveRecoveryPrepared = {
            observer.onInitialMoveRecoveryPrepared = nil
            do {
                try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1234)],
                                                      ofItemAtPath: destination.path)
                if interruption == .failPersist {
                    await executor.failNextPersist()
                    return
                }
                await executor.afterNextPersist(failReturn: interruption != .edit) {
                    guard interruption == .edit else { return }
                    owner.model.tabStore.updateActiveDocument { $0.updatingText(latest) }
                    #expect(await owner.model.activeDocument?.persistRecovery() == true)
                }
            } catch {
                Issue.record(error)
            }
        }
        await observer.applyMove(snapshot, to: source, model: owner.model)
        if interruption == .failPersist {
            try await retryFailedPersist(observer)
        }
        try await fixture.expectRestoredDraft(latest)
        try await checkNextMove(interruption, latest: latest, fixture: fixture, owner: owner)
    }

    private func checkNextMove(
        _ interruption: Interruption, latest: String, fixture: WindowSessionFixture, owner: WindowController
    ) async throws {
        let observer = owner.externalFileController
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.url("B")
        fixture.sessions.acceptsWrites = interruption != .refuseCleanSession
        let target = try await nextMove(interruption, latest: latest, fixture: fixture, owner: owner)
        let current = try #require(owner.model.activeDocument)
        let fresh = try source.fileStore.readSnapshot(from: target)
        await observer.applyMove(fresh, to: current, model: owner.model)
        observer.retryRecoveryCleanup()
        await observer.drainRecovery()
        #expect(observer.recoveryRetryKind == nil)
        #expect(owner.model.activeDocument?.fileURL == target)
        if interruption == .refuseCleanSession {
            try await checkLaterPublication(fixture, owner: owner, text: latest)
            return
        }
        #expect(observer.moveRollback == nil)
        if interruption.returnsClean {
            try await expectUnusedDraftRetired(source.recoveryBuffer, at: destination)
        }
        #expect(await fixture.coordinator.saveSessionForTermination().persisted)
        #expect(try Data(contentsOf: target) == Data((interruption.returnsClean ? latest : "disk").utf8))
        try await fixture.expectRestoredDraft(latest)
    }

    private func checkLaterPublication(
        _ fixture: WindowSessionFixture, owner: WindowController, text: String
    ) async throws {
        let observer = owner.externalFileController
        await observer.bindTask?.value
        await observer.monitor.cancel()
        let destination = fixture.url("B")
        let confirmed = fixture.url("C")
        try #require(fixture.sessions.loadSession()?.tabs.first?.fileURL == fixture.url("A"))
        try await fixture.expectRestoredDraft(text)
        fixture.sessions.acceptsWrites = true
        try #require(await fixture.coordinator.saveSessionResult().persisted)
        try #require(fixture.sessions.loadSession()?.tabs.first?.fileURL == confirmed)
        await observer.drainRecovery()
        try await expectUnusedDraftRetired(fixture.coordinator.recoveryBuffer, at: destination)
        let edit = text + "after retry\r\n"
        owner.model.tabStore.updateActiveDocument { $0.updatingText(edit) }
        let current = try #require(owner.model.activeDocument)
        try #require(await current.persistRecovery())
        try FileManager.default.moveItem(at: confirmed, to: destination)
        let snapshot = try current.fileStore.readSnapshot(from: destination)
        await observer.applyMove(snapshot, to: current, model: owner.model)
        observer.retryRecoveryCleanup()
        await observer.drainRecovery()
        #expect(observer.recoveryRetryKind == nil)
        #expect(owner.model.activeDocument?.fileURL == destination)
        #expect(await fixture.coordinator.saveSessionForTermination().persisted)
        #expect(try Data(contentsOf: destination) == Data(text.utf8))
        try await fixture.expectRestoredDraft(edit)
    }

    private func retryFailedPersist(_ observer: ExternalFileController) async throws {
        try #require(observer.recoveryRetryKind == .persist)
        observer.retryRecoveryCleanup()
        await observer.drainRecovery()
        try #require(observer.recoveryRetryKind == nil)
    }

    private func expectUnusedDraftRetired(_ buffer: RecoveryBuffer, at destination: URL) async throws {
        #expect(try await buffer.pendingMigrations().isEmpty)
        #expect(try await buffer.load(for: destination.absoluteString) == nil)
    }

    private func nextMove(
        _ interruption: Interruption, latest: String, fixture: WindowSessionFixture, owner: WindowController
    ) async throws -> URL {
        let destination = fixture.url("B")
        guard interruption.returnsClean else { return destination }

        // Finder puts A back. An external save then matches the draft.
        let observer = owner.externalFileController
        let original = fixture.url("A")
        try FileManager.default.moveItem(at: destination, to: original)
        try Data(latest.utf8).write(to: original)
        let source = try #require(owner.model.activeDocument)
        try observer.handle(.available(source.fileStore.readSnapshot(from: original)))
        try await ExternalSourceFidelityTests().waitUntil("returned source cleaned") {
            owner.model.activeDocument?.state == .clean
        }
        await observer.drainRecovery()
        let target = fixture.url("C")
        try FileManager.default.moveItem(at: original, to: target)
        return target
    }
}
