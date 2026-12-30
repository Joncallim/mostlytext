@testable import FileCore
import Foundation
@testable import MacDown2
import Testing

extension SessionViewStateRoundTripTests {
    @Test func theFirstEditAfterFailedQuitSavesTheSurvivingWindow() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        _ = try fixture.openDraft("A", clean: true)
        let survivor = try fixture.openDraft("B")
        let coordinator = fixture.coordinator
        let closing = try #require(coordinator.controllers.first)
        let remaining = try #require(coordinator.controllers.last)
        defer { closing.close() }
        fixture.sessions.acceptsWrites = true
        try #require(await coordinator.saveSession())
        coordinator.scheduleSaveSession()
        coordinator.afterSessionRecoveryPersisted = {
            coordinator.afterSessionRecoveryPersisted = nil
            coordinator.removeController(closing)
            fixture.sessions.acceptsWrites = false
        }

        let quit = await coordinator.saveSessionForTermination()
        try #require(!quit.persisted)
        try #require(fixture.sessions.loadSession()?.tabs.count == 2)
        fixture.sessions.acceptsWrites = true
        survivor.tabStore.updateActiveDocument { $0.edited(text: "another edit") }
        coordinator.requestSessionRefresh(for: remaining)
        await coordinator.awaitScheduledSessionSaveForTesting()
        #expect(fixture.sessions.loadSession()?.tabs.map(\.fileURL) == [fixture.url("B")])
        let document = try #require(survivor.activeDocument)
        let saved = try await document.recoveryBuffer.load(for: document.id, epoch: document.recoveryEpoch)
        #expect(saved?.isExactlyEqual(to: "another edit") == true)
    }

    @Test func aPendingEditCannotSilentlyDropAnotherWindow() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let first = try fixture.openDraft("A")
        _ = try fixture.openDraft("B")
        let coordinator = fixture.coordinator
        let owner = try #require(coordinator.controllers.first)
        defer { owner.close() }
        fixture.sessions.acceptsWrites = true
        try #require(await coordinator.saveSession())
        let before = try #require(fixture.sessions.loadSession())
        try #require(before.tabs.count == 2)
        coordinator.requestSessionRefresh(for: owner)
        coordinator.controllers.removeAll { $0.model === first }
        await coordinator.awaitScheduledSessionSaveForTesting()
        #expect(fixture.sessions.loadSession()?.tabs.map(\.fileURL) == before.tabs.map(\.fileURL))
        coordinator.scheduleSaveSession()
        await coordinator.awaitScheduledSessionSaveForTesting()
        #expect(fixture.sessions.loadSession()?.tabs.map(\.fileURL) == [fixture.url("B")])
    }

    @Test func failedCleanupDuringRecoveryKeepsTheTerminationRetryOwner() async throws {
        try await quitDuringSave(releaseBeforeCommit: true)
    }

    @Test func heldSaveCannotOutliveATerminationDecision() async throws {
        try await quitDuringSave(releaseBeforeCommit: false)
    }

    private func heldRemovalBuffer(
        _ directory: URL, signal: AsyncStream<Void>.Continuation, release: DispatchSemaphore
    ) -> RecoveryBuffer {
        RecoveryBuffer(
            recoveryDirectory: directory.appendingPathComponent("Recovery"),
            hooks: RecoveryBufferHooks(beforeRecoveryRemoval: { _ in
                guard case .enqueued = signal.yield(()) else { return }
                signal.finish()
                #expect(release.wait(timeout: .now() + 10) == .success)
                throw CocoaError(.fileWriteUnknown)
            })
        )
    }

    private func quitDuringSave(releaseBeforeCommit: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let (entered, signal) = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let buffer = heldRemovalBuffer(directory, signal: signal, release: release)
        let sessions = MemorySessionStore()
        let coordinator = try coordinatorWithOneTab(sessions: sessions, directory: directory, recoveryBuffer: buffer)
        let controller = try #require(coordinator.controllers.first)
        try await settleInitialMonitoring(of: coordinator)
        try #require(await coordinator.saveSession())
        let frozen = try #require(sessions.session)
        let before = sessions.publicationCount
        // Start after the clean tab is published but before the writer
        // knows that its recovery entry could not be removed.
        let save = Task { await controller.model.saveWithoutDestinationPrompt() }
        try #require(await FolderSearchGate.waitForEntry(entered, timeout: .seconds(5)))
        let original = try #require(controller.model.activeDocument)
        try #require(!controller.model.hasPendingRecoveryCleanup)
        if releaseBeforeCommit {
            coordinator.afterSessionRecoveryPersisted = { [weak coordinator] in
                coordinator?.afterSessionRecoveryPersisted = nil
                release.signal()
                _ = await save.value
            }
        }

        let result = await coordinator.saveSessionForTermination()
        if !releaseBeforeCommit {
            #expect(controller.model.isSavingActiveDocument)
            #expect(!result.persisted)
            release.signal()
            _ = await save.value
        }
        try #require(controller.model.hasPendingRecoveryCleanup)
        #expect(controller.model.activeDocument?.mutationGeneration == original.mutationGeneration)
        #expect(sessions.publicationCount == before)
        #expect(sessions.session == frozen)
        guard case let .pendingRecoveryCleanup(owner) = result else {
            Issue.record("A newly failed cleanup must keep termination suspended")
            return
        }
        #expect(owner === controller)

        await owner.model.retryRecoveryCleanup()
        #expect(!owner.model.hasPendingRecoveryCleanup)
        #expect(await coordinator.saveSessionForTermination().persisted)
        #expect(sessions.publicationCount == before + 1)
    }

    @Test(arguments: [false, true])
    func dirtyEditDuringRecoveryCannotPublishAnOlderTerminationSnapshot(injectBaselineObservation: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = try coordinatorWithOneTab(sessions: sessions, directory: directory)
        let controller = try #require(coordinator.controllers.first)
        try await settleInitialMonitoring(of: coordinator)
        let baselineSnapshot = try baselineSnapshot(of: controller)
        await coordinator.awaitScheduledSessionSaveForTesting()
        controller.model.tabStore.updateActiveDocument { $0.edited(text: "first edit") }
        controller.updateTitleAndEditedState()
        await coordinator.awaitScheduledSessionSaveForTesting()
        #expect(sessions.publicationCount > 0)
        sessions.session = nil
        sessions.publicationCount = 0
        let firstDocument = try #require(controller.model.activeDocument)
        let (firstGate, secondGate) = (FirstCallGate(), FirstCallGate())
        var rejectedSnapshots: [(superseded: Bool, documentChanged: Bool)] = []
        coordinator.afterSessionPublicationRejected = { superseded, documentChanged in
            rejectedSnapshots.append((superseded, documentChanged))
        }
        defer { [firstGate, secondGate].forEach { $0.release() } }
        var recoveryPasses = 0
        coordinator.afterSessionRecoveryPersisted = {
            recoveryPasses += 1
            if recoveryPasses == 1 {
                await firstGate.pass()
            } else if recoveryPasses == 2 {
                await secondGate.pass()
            }
        }

        let termination = Task { @MainActor in await coordinator.saveSessionForTermination() }
        try await waitForCondition { firstGate.entered }

        // A dirty edit must invalidate the actual document, even while Quit owns publication.
        controller.model.tabStore.updateActiveDocument { $0.edited(text: "second edit") }
        let currentDocument = try #require(controller.model.activeDocument)
        #expect(currentDocument.mutationGeneration > firstDocument.mutationGeneration)
        firstGate.release()
        try await waitForCondition { secondGate.entered }

        #expect(sessions.publicationCount == 0)
        let recovered = try await currentDocument.recoveryBuffer.load(
            for: currentDocument.id, epoch: currentDocument.recoveryEpoch
        )
        #expect(recovered?.isExactlyEqual(to: "second edit") == true)
        if injectBaselineObservation {
            try await applyBaselineObservation(baselineSnapshot, to: controller, expecting: currentDocument)
        }
        secondGate.release()

        let result = await termination.value
        expectPublication(result, sessions, currentDocument, rejectedSnapshots, injectBaselineObservation)
    }

    @Test func terminationOwnsTheSessionLaneWhenAnotherSaveIsScheduled() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = try coordinatorWithOneTab(sessions: sessions, directory: directory)
        await coordinator.awaitScheduledSessionSaveForTesting()
        sessions.session = nil
        sessions.publicationCount = 0

        var explicitRecoveryPasses = 0
        coordinator.afterSessionRecoveryPersisted = {
            explicitRecoveryPasses += 1
            if explicitRecoveryPasses == 1 {
                coordinator.scheduleSaveSession()
            }
        }

        let result = await coordinator.saveSessionForTermination()
        await coordinator.awaitScheduledSessionSaveForTesting()

        #expect(result.persisted)
        #expect(explicitRecoveryPasses == 2)
        let currentDocument = try #require(coordinator.controllers.first?.model.activeDocument)
        #expect(sessions.session?.tabs.first?.documentRecoveryEpoch == currentDocument.recoveryEpoch)
    }

    @Test func terminationDrainsAnAutosaveBeforeLaunchRestoreCompletes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = try coordinatorWithOneTab(sessions: sessions, directory: directory)
        await coordinator.awaitScheduledSessionSaveForTesting()
        sessions.session = nil
        sessions.publicationCount = 0

        let autosaveGate = FirstCallGate()
        let restoreGate = FirstCallGate()
        defer {
            autosaveGate.release()
            restoreGate.release()
        }
        var recoveryPasses = 0
        var autosaveResumed = false
        var autosaveWasCancelledOnResume = false
        coordinator.afterSessionRecoveryPersisted = {
            recoveryPasses += 1
            if recoveryPasses == 1 {
                await autosaveGate.pass()
                autosaveWasCancelledOnResume = Task.isCancelled
                autosaveResumed = true
            }
        }

        coordinator.restoreTask = Task { @MainActor in await restoreGate.pass() }
        try await waitForCondition { restoreGate.entered }

        coordinator.scheduleSaveSession()
        try await waitForCondition { autosaveGate.entered }

        let termination = Task { @MainActor in await coordinator.saveSessionForTermination() }
        try await waitForCondition { coordinator.terminationSaveInProgress }
        autosaveGate.release()
        try await waitForCondition { autosaveResumed }

        #expect(autosaveWasCancelledOnResume)
        #expect(sessions.publicationCount == 0)
        restoreGate.release()

        let result = await termination.value

        #expect(result.persisted)
        #expect(recoveryPasses == 2)
        #expect(sessions.publicationCount == 1)
        let currentDocument = try #require(coordinator.controllers.first?.model.activeDocument)
        #expect(sessions.session?.tabs.first?.documentRecoveryEpoch == currentDocument.recoveryEpoch)
    }

    private func baselineSnapshot(of controller: WindowController) throws -> FileSnapshot {
        let baseline = try #require(controller.model.activeDocument)
        return try FileSnapshot(
            text: baseline.text, encoding: baseline.encoding.encoding, bom: baseline.encoding.bom,
            revision: #require(baseline.lastKnownRevision)
        )
    }

    private func applyBaselineObservation(
        _ snapshot: FileSnapshot, to controller: WindowController, expecting document: FileDocument
    ) async throws {
        // The unchanged disk baseline still advances dirty-document metadata.
        controller.externalFileController.handle(.available(snapshot))
        try await waitForCondition {
            controller.model.activeDocument?.mutationGeneration != document.mutationGeneration
        }
        let observed = try #require(controller.model.activeDocument)
        #expect(observed.id == document.id)
        #expect(observed.recoveryEpoch == document.recoveryEpoch)
        #expect(observed.text.isExactlyEqual(to: "second edit"))
        #expect(observed.mutationGeneration > document.mutationGeneration)
    }

    private func expectPublication(
        _ result: SessionSaveResult, _ sessions: MemorySessionStore, _ currentDocument: FileDocument,
        _ rejectedSnapshots: [(superseded: Bool, documentChanged: Bool)], _ injectBaselineObservation: Bool
    ) {
        if injectBaselineObservation {
            #expect(!result.persisted)
            #expect(sessions.publicationCount == 0)
            #expect(sessions.session == nil)
            #expect(rejectedSnapshots.contains { $0.superseded && $0.documentChanged })
        } else {
            #expect(result.persisted, "Publication rejections: \(rejectedSnapshots)")
            #expect(sessions.publicationCount == 1)
            #expect(sessions.session?.tabs.first?.documentRecoveryEpoch == currentDocument.recoveryEpoch)
        }
    }

    func waitForCondition(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0 ..< 1000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition())
    }
}
