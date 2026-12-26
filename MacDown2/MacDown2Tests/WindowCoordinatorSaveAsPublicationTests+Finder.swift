import AppKit
import FileCore
import FileTree
@testable import MacDown2
import Testing
@testable import Workspace

extension WindowCoordinatorSaveAsPublicationTests {
    @Test(arguments: [false, true])
    func quitCannotConfirmAPathWhileFinderAdoptionIsPending(duringQuit: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let coordinator = fixture.coordinator
        let owner = try await fixture.openForFinderMove(clean: true)
        let observer = owner.externalFileController
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.url("B")
        try FileManager.default.moveItem(at: fixture.url("A"), to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        let prepared = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        var move: Task<Void, Never>?
        let start: @MainActor () async -> Void = {
            observer.onInitialMoveRecoveryPrepared = {
                prepared.continuation.finish()
                for await _ in release.stream {}
            }
            move = Task { @MainActor in
                defer { prepared.continuation.finish() }
                await observer.applyMove(snapshot, to: source, model: owner.model)
            }
            for await _ in prepared.stream {}
        }
        if duringQuit {
            coordinator.afterSessionRecoveryPersisted = {
                coordinator.afterSessionRecoveryPersisted = nil
                await start()
            }
        } else {
            await start()
        }
        let writes = fixture.sessions.attemptedURLs.count
        let result = await coordinator.saveSessionForTermination()
        #expect(observer.pendingMove != nil)
        #expect(!result.persisted)
        #expect(fixture.sessions.attemptedURLs.count == writes)
        if result.persisted {
            await fixture.expectFinderRestart(clean: true)
        }
        observer.onInitialMoveRecoveryPrepared = nil
        release.continuation.finish()
        await move?.value
        try #require(owner.model.activeDocument?.fileURL == destination)
        try #require(fixture.sessions.loadSession()?.tabs.first?.fileURL == destination)
        try #require(await coordinator.saveSessionForTermination().persisted)
        await fixture.expectFinderRestart(clean: true)
        #expect(try Data(contentsOf: destination) == Data("disk".utf8))
    }

    @Test(arguments: [false, true])
    func quitKeepsTheExactFinderRecoveryRetry(clean: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let executor = FailFirstMoveMigrationExecutor(failRemoval: clean)
        let owner = try await fixture.openForFinderMove(clean: clean, executor: executor)
        let observer = owner.externalFileController
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.url("B")
        try FileManager.default.moveItem(at: fixture.url("A"), to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        await observer.applyMove(snapshot, to: source, model: owner.model)
        try #require(observer.recoveryRetryKind == (clean ? .remove : .migrate))
        try #require(observer.preparingMoveGeneration == nil)
        let writes = fixture.sessions.attemptedURLs.count
        let result = await fixture.coordinator.saveSessionForTermination()
        if case let .pendingRecoveryCleanup(target) = result {
            #expect(target === owner)
        } else {
            Issue.record("Quit must keep the Finder move's recovery owner")
        }
        #expect(!result.persisted)
        #expect(fixture.sessions.attemptedURLs.count == writes)
        if result.persisted {
            await fixture.expectFinderRestart(clean: clean)
        }
        observer.retryRecoveryCleanup()
        await observer.drainRecovery()
        #expect(observer.recoveryRetryKind == nil)
        #expect(observer.pendingMove == nil)
        try #require(owner.model.activeDocument?.fileURL == destination)
        try #require(await fixture.coordinator.saveSessionForTermination().persisted)
        await fixture.expectFinderRestart(clean: clean)
        #expect(try Data(contentsOf: destination) == Data("disk".utf8))
    }

    @Test func quitRetryCannotAcceptADifferentFinderMove() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let executor = FailFirstMoveMigrationExecutor(failRemoval: true)
        let owner = try await fixture.openForFinderMove(clean: true, executor: executor)
        let observer = owner.externalFileController
        let coordinator = fixture.coordinator
        var previous: (@MainActor () async -> Void)?
        for name in ["B", "C"] {
            let source = try #require(owner.model.activeDocument)
            let url = try #require(source.fileURL)
            await observer.bindTask?.value
            await observer.monitor.cancel()
            await executor.failNextRemoval()
            let destination = fixture.url(name)
            try FileManager.default.moveItem(at: url, to: destination)
            let snapshot = try source.fileStore.readSnapshot(from: destination)
            await observer.applyMove(snapshot, to: source, model: owner.model)
            guard case let .pendingRecoveryCleanup(target) = await coordinator.saveSessionForTermination() else {
                Issue.record("Quit lost the retry while the move was pending")
                return
            }
            try #require(target === owner)
            let retry = coordinator.terminationRecoveryRetry(for: target)
            await previous?()
            try #require(owner.model.activeDocument?.fileURL == url)
            try #require(observer.recoveryRetryKind == .remove)
            await retry()
            try #require(observer.recoveryRetryKind == nil)
            try #require(owner.model.activeDocument?.fileURL == destination)
            try #require(await coordinator.saveSessionForTermination().persisted)
            #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == destination)
            #expect(try Data(contentsOf: destination) == Data("disk".utf8))
            previous = retry
        }
    }
}

extension WindowCoordinatorSaveAsPublicationTests {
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

    @Test(arguments: [false, true])
    func retryUsesTheLatestDraftAfterAnInterruptedReturn(failReturn: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let executor = FailFirstMoveMigrationExecutor(failMigration: false)
        let owner = try await fixture.openForFinderMove(clean: false, executor: executor)
        let observer = owner.externalFileController
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.url("B")
        let latest = failReturn ? source.text : source.text + "edited again\r\n"
        try FileManager.default.moveItem(at: fixture.url("A"), to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        fixture.sessions.acceptsWrites = false
        observer.onInitialMoveRecoveryPrepared = {
            observer.onInitialMoveRecoveryPrepared = nil
            do {
                try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1234)],
                                                      ofItemAtPath: destination.path)
                await executor.afterNextPersist(failReturn: failReturn) {
                    guard !failReturn else { return }
                    owner.model.tabStore.updateActiveDocument { $0.updatingText(latest) }
                    #expect(await owner.model.activeDocument?.persistRecovery() == true)
                }
            } catch {
                Issue.record(error)
            }
        }
        await observer.applyMove(snapshot, to: source, model: owner.model)
        try await fixture.expectRestoredDraft(latest)
        let current = try #require(owner.model.activeDocument)
        let fresh = try source.fileStore.readSnapshot(from: destination)
        fixture.sessions.acceptsWrites = true
        await observer.applyMove(fresh, to: current, model: owner.model)
        observer.retryRecoveryCleanup()
        await observer.drainRecovery()
        #expect(observer.recoveryRetryKind == nil)
        #expect(owner.model.activeDocument?.fileURL == destination)
        #expect(await fixture.coordinator.saveSessionForTermination().persisted)
        #expect(try Data(contentsOf: destination) == Data("disk".utf8))
        try await fixture.expectRestoredDraft(latest)
    }
}
