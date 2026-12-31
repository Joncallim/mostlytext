import AppKit
import CommandBridge
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension LaunchRestoreSettlingTests {
    enum SaveInterruption: CaseIterable {
        case timerBeforeRetry
        case timerDuringRetry
        case secondFileRead
    }

    /// Even a read of unchanged disk bytes advances a restored dirty document.
    /// Exercise the timer during the last possible attempt, and separately
    /// require a refusal when another real observation invalidates that attempt.
    @Test(arguments: SaveInterruption.allCases)
    func onlyACurrentRestoredDraftCanPublishAcrossAnAutosave(_ event: SaveInterruption) async throws {
        let (coordinator, root) = try await makeCoordinatorWithADirtySession(isolateDocument: true)
        defer {
            clearPublicationHooks(coordinator)
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }
        let original = try #require(coordinator.launchSession?.tabs.first)
        let sessionURL = root.appendingPathComponent("session.json")
        await coordinator.restoreUnsavedSessionTabs()
        try await prepareRestoredDraftSave(coordinator, original: original)
        let before = try Data(contentsOf: sessionURL)
        let controller = try #require(coordinator.controllers.first)
        let refreshAgain = event == .secondFileRead
        var captures = 0
        var timer: Task<Void, Never>?
        var callbackError: (any Error)?
        var changedRejections: [Bool] = []
        coordinator.afterSessionPublicationRejected = { superseded, changed in
            changedRejections.append(superseded && changed)
        }
        coordinator.afterSessionRecoveryPersisted = { [weak controller] in
            captures += 1
            guard let controller, captures <= 2, callbackError == nil else { return }
            do {
                if captures == 1 || refreshAgain {
                    timer = try await self.observeRestoredBaseline(controller)
                }
                if !refreshAgain, captures == 2 || event == .timerBeforeRetry {
                    try await self.waitForTimer(timer, sessionURL: sessionURL, unchanged: before)
                }
            } catch {
                callbackError = error
            }
        }

        if refreshAgain {
            try await checkRefusal(coordinator, original: original, sessionURL: sessionURL, unchanged: before)
        } else {
            #expect(await coordinator.saveSession())
        }
        clearPublicationHooks(coordinator)
        if let callbackError {
            throw callbackError
        }
        #expect(captures == 2)
        #expect(changedRejections == (refreshAgain ? [true, true] : [true]))
        if refreshAgain {
            #expect(await coordinator.saveSession())
        }
        try await checkRestoredDraft(coordinator, original: original, sessionURL: sessionURL, pinned: true)
    }

    private func clearPublicationHooks(_ coordinator: WindowCoordinator) {
        coordinator.afterSessionRecoveryPersisted = nil
        coordinator.afterSessionPublicationRejected = nil
    }

    private func checkRefusal(
        _ coordinator: WindowCoordinator, original: TabRecord, sessionURL: URL, unchanged: Data
    ) async throws {
        // Quit drains timers, so only the two file observations can displace these captures.
        let result = await coordinator.saveSessionForTermination()
        guard case .sessionPublicationFailed = result else {
            Issue.record("Expected two stale captures to prevent publication, got \(result)")
            return
        }
        #expect(try Data(contentsOf: sessionURL) == unchanged)
        try await checkRestoredDraft(coordinator, original: original, sessionURL: sessionURL, pinned: false)
    }

    private func waitForTimer(_ scheduled: Task<Void, Never>?, sessionURL: URL, unchanged: Data) async throws {
        let timer = try #require(scheduled)
        // A regression could let the timer itself enter the recovery callback.
        // A bounded wait reports that failure instead of awaiting itself forever.
        let finished = AsyncStream<Void>.makeStream()
        defer { finished.continuation.finish() }
        Task { @MainActor in
            await timer.value
            finished.continuation.yield(())
        }
        try #require(await FolderSearchGate.waitForEntry(finished.stream, timeout: .seconds(5)))
        #expect(!timer.isCancelled)
        #expect(try Data(contentsOf: sessionURL) == unchanged)
    }

    func saveWelcomeDrafts(
        _ coordinator: WindowCoordinator, owner: WindowController, replaceDuringWrite: Bool
    ) async throws {
        var replaced = false
        defer { coordinator.afterSessionRecoveryPersisted = nil }
        if replaceDuringWrite {
            // A window can request another save between writing draft
            // recovery and publishing the tab list.
            coordinator.afterSessionRecoveryPersisted = { [weak coordinator, weak owner] in
                guard let coordinator, let owner, !replaced, !Task.isCancelled,
                      let writer = coordinator.saveTask else { return }
                replaced = true
                coordinator.scheduleSaveSession(for: owner)
                #expect(Task.isCancelled && writer.isCancelled)
                #expect(coordinator.saveTask != nil && coordinator.saveTask != writer)
            }
        }
        coordinator.scheduleSaveSession()
        // Restoring the saved draft replaces the first timer. Its
        // initial disk observation can also replace the next one.
        // Follow only the work the app scheduled, never force a save.
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while let pending = coordinator.saveTask {
            let finished = AsyncStream<Void>.makeStream()
            let waiter = Task { @MainActor in
                await pending.value
                finished.continuation.yield(())
            }
            defer {
                waiter.cancel()
                finished.continuation.finish()
            }
            let remaining = ContinuousClock.now.duration(to: deadline)
            try #require(remaining > .zero)
            try #require(await FolderSearchGate.waitForEntry(finished.stream, timeout: remaining))
            try #require(coordinator.saveTask != pending)
        }
        #expect(!coordinator.editRefresh.structuralChange && !coordinator.editRefresh.requested)
        #expect(replaced == replaceDuringWrite)
    }

    /// The monitor queues its first observation on the main actor after binding.
    /// Wait for a new handled read before draining the resulting startup save.
    func prepareRestoredDraftSave(_ coordinator: WindowCoordinator, original: TabRecord) async throws {
        let controller = try #require(coordinator.controllers.first)
        await controller.externalFileController.bindTask?.value
        try await observeRestoredBaseline(controller)
        await coordinator.awaitScheduledSessionSaveForTesting()
        try #require(coordinator.saveTask == nil)
        let persisted = try #require(coordinator.sessionStore.loadSession()?.tabs.first)
        try #require(persisted.id == original.id && !persisted.isPinned)
        // The next save has to publish something new. An old session with
        // the right recovery epoch is insufficient evidence by itself.
        controller.model.tabStore.togglePin(original.id)
        try #require(controller.model.tabStore.activeTab?.isPinned == true)
    }

    @discardableResult
    private func observeRestoredBaseline(_ controller: WindowController) async throws -> Task<Void, Never>? {
        let external = controller.externalFileController
        let document = try #require(controller.model.activeDocument)
        let file = try #require(document.fileURL).standardizedFileURL
        let binding = external.lifecycleGeneration
        let previous = await external.monitor.currentRequestGeneration()
        let signal = AsyncStream<Void>.makeStream()
        var handled: DocumentFileObservationContext?
        var scheduled: Task<Void, Never>?
        external.afterObservationContextHandled = { [weak controller] context in
            guard context.bindingGeneration == binding, context.requestGeneration > previous,
                  context.expectedURL.standardizedFileURL == file else { return }
            handled = context
            // A pending timer can already have yielded and cleared its slot by the
            // next recovery callback. Keep the one scheduled by this observation.
            scheduled = controller?.coordinator?.saveTask
            signal.continuation.yield(())
        }
        defer {
            external.afterObservationContextHandled = nil
            signal.continuation.finish()
        }
        await external.monitor.requestRefresh(expectedURL: file, bindingToken: binding)
        try #require(await FolderSearchGate.waitForEntry(signal.stream, timeout: .seconds(5)))
        let latest = await external.monitor.currentRequestGeneration()
        let context = try #require(handled)
        try #require(context.requestGeneration == latest && binding == external.lifecycleGeneration)
        guard case let .available(snapshot) = context.observation else {
            throw CocoaError(.fileReadUnknown)
        }
        let live = try #require(controller.model.activeDocument)
        try #require(snapshot.revision == document.lastKnownRevision)
        try #require(snapshot.text.isExactlyEqual(to: "on disk"))
        try #require(live.mutationGeneration > document.mutationGeneration)
        try #require(live.recoveryEpoch == document.recoveryEpoch)
        try #require(live.state == .dirty && live.text.isExactlyEqual(to: "unsaved"))
        return scheduled
    }

    func checkRestoredDraft(
        _ coordinator: WindowCoordinator, original: TabRecord, sessionURL: URL, pinned: Bool
    ) async throws {
        let file = try #require(original.fileURL)
        let epoch = try #require(original.documentRecoveryEpoch)
        let session = try #require(WorkspaceSessionStore(fileURL: sessionURL).loadSession())
        let record = try #require(session.tabs.first)
        #expect(session.tabs.count == 1)
        #expect(record.id == original.id)
        #expect(record.fileURL == file)
        #expect(record.documentRecoveryEpoch == epoch)
        #expect(record.isPinned == pinned)
        let payload = await coordinator.recoveryBuffer.recoveryLocation(for: file.absoluteString, epoch: epoch)
        #expect(try Data(contentsOf: payload) == Data("unsaved".utf8))
        #expect(try Data(contentsOf: file) == Data("on disk".utf8))
        let live = try #require(coordinator.controllers.first?.model.activeDocument)
        #expect(live.recoveryEpoch == epoch)
        #expect(live.state == .dirty)
        #expect(live.text.isExactlyEqual(to: "unsaved"))
    }
}

extension LaunchRestoreSettlingTests {
    /// The fixture has exactly two deferred files. The second is queued
    /// behind a held read. Observe both requests, independent of how long
    /// it takes to load and present the first file on this machine.
    func closeFirstAfterBothRequests(
        _ coordinator: WindowCoordinator, firstURL clean: URL, secondURL second: URL
    ) async throws -> NSWindow {
        let (requests, received) = AsyncStream<Void>.makeStream()
        let queue = coordinator.documentOpens
        queue.onEnqueue = { received.yield(()) }
        defer { queue.onEnqueue = nil }
        coordinator.firstRunWindow?.close()
        coordinator.firstRunWindow = nil
        coordinator.scheduleSessionRestore { false }
        Task { @MainActor in
            await coordinator.awaitLaunchRestore()
            received.finish()
        }
        var arrivals = requests.makeAsyncIterator()
        try #require(await arrivals.next() != nil)
        try #require(await arrivals.next() != nil)
        let first = try #require(coordinator.controllerForDocument(url: clean))
        try #require(coordinator.controllerForDocument(url: second) == nil)
        let retired = try #require(first.window)
        retired.animationBehavior = .none
        defer {
            if retired.isVisible {
                retired.close()
            }
        }
        // A user close includes the asynchronous recovery retirement.
        retired.performClose(nil)
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !first.isClosed, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(first.isClosed && coordinator.controllerForDocument(url: clean) == nil)
        try #require(!retired.isVisible)
        #expect(WindowCoordinator.tabHost(retired) == nil)
        #expect(coordinator.controllerForDocument(url: second) == nil)
        return retired
    }

    func whileCommandIsReading(
        _ receiver: CommandApplicationReceiver, request: CommandOpenRequest,
        gate: FolderSearchGate, mailbox: CommandReplyMailbox, run: () async throws -> Void
    ) async throws {
        let finished = AsyncStream<Void>.makeStream()
        try receiver.submit(
            CommandValidatedInput(request: request, bytes: nil),
            subscriber: UUID(),
            mailbox: mailbox,
            retaining: {
                // Only the read hook can signal entry. Even a successful
                // command that skipped the hook must fail setup.
                gate.release()
                finished.continuation.yield(())
                finished.continuation.finish()
            }
        )
        do {
            var reads = gate.entered.makeAsyncIterator()
            try #require(await reads.next() != nil)
            try await run()
        } catch {
            // The receiver owns its own task. Prevent late windows, then
            // drain it independently of a cancelled test before removing files.
            receiver.suspendAdmission()
            gate.release()
            let drained = await Task {
                await FolderSearchGate.waitForEntry(finished.stream, timeout: .seconds(5))
            }.value
            #expect(drained)
            throw error
        }
    }
}
