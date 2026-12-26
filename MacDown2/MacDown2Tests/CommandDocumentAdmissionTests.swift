import AppKit
import CommandBridge
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    @Test func activationWaitFollowsTheFocusedDocumentUntilItCloses() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let coordinator = try coordinatorWithOneTab(sessions: MemorySessionStore(), directory: directory)
        defer { coordinator.controllers.forEach { $0.window?.close() } }
        let first = try #require(coordinator.controllers.first)
        try await settleInitialMonitoring(of: coordinator)
        let url = directory.appendingPathComponent("focused.md")
        try Data("second".utf8).write(to: url)
        await coordinator.openDocument(at: url, useAmbientWindow: false)
        let focused = try #require(coordinator.controllerForDocument(url: url))
        let window = try #require(focused.window)
        try #require(first !== focused && coordinator.controllers.first === first)
        window.animationBehavior = .none
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        try await waitForCommand { NSApp.keyWindow === window }
        let receiver = coordinator.makeCommandReceiver()
        let request = try CommandOpenRequest(paths: [], wait: true)
        let mailbox = CommandReplyMailbox()
        try receiver.submit(CommandValidatedInput(request: request, bytes: nil), subscriber: UUID(), mailbox: mailbox)
        try await waitForCommand { mailbox.snapshot?.events.isEmpty == false }
        #expect(mailbox.snapshot?.events == [.accepted(requestID: request.id, openedCount: 1, failures: [])])
        #expect(mailbox.snapshot?.isTerminal == false)
        #expect(NSApp.keyWindow === window)
        window.close()
        #expect(!first.isClosed)
        #expect(mailbox.snapshot?.events.last == .finished(requestID: request.id))
    }

    @Test func commandAliasesShareOneWindowAndSaveAsDoesNotFinishTheWait() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let coordinator = try coordinatorWithOneTab(sessions: MemorySessionStore(), directory: directory)
        let controller = try #require(coordinator.controllers.first)
        defer { controller.window?.close() }
        try await settleInitialMonitoring(of: coordinator)
        let before = try #require(controller.model.activeDocument)
        let path = try #require(before.fileURL).path
        let lifetime = controller.commandDocumentLifetime
        let receiver = coordinator.makeCommandReceiver()
        let request = try CommandOpenRequest(paths: [path, path], wait: true)
        let mailbox = CommandReplyMailbox()
        try receiver.submit(CommandValidatedInput(request: request, bytes: nil), subscriber: UUID(), mailbox: mailbox)
        try await waitForCommand { mailbox.snapshot?.events.isEmpty == false }
        #expect(coordinator.controllers.count == 1)
        #expect(mailbox.snapshot?.events == [.accepted(requestID: request.id, openedCount: 1, failures: [])])

        let destination = directory.appendingPathComponent("saved-as.md")
        await controller.model.saveAs(to: destination, expecting: before)
        #expect(controller.model.activeDocument?.fileURL == destination)
        #expect(controller.commandDocumentLifetime == lifetime)
        #expect(mailbox.snapshot?.isTerminal == false)

        controller.window?.close()
        #expect(mailbox.snapshot?.isTerminal == true)
        #expect(mailbox.snapshot?.events.last == .finished(requestID: request.id))
    }

    @Test func ordinaryNewFileOpenAdmitsBeforeTheWindowIsPublished() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let coordinator = try coordinatorWithOneTab(sessions: MemorySessionStore(), directory: directory)
        defer { coordinator.controllers.forEach { $0.window?.close() } }
        let url = directory.appendingPathComponent("second.md")
        try Data("# Second".utf8).write(to: url)
        var admitted = false
        await coordinator.openDocument(at: url, useAmbientWindow: false, admitting: { controller in
            #expect(!controller.isClosed)
            #expect(controller.window?.isVisible == false)
            #expect(!coordinator.controllers.contains(where: { $0 === controller }))
            admitted = true
            return true
        })
        #expect(admitted)
        #expect(coordinator.controllers.count == 2)
    }

    @Test func stdinPersistenceFailureDoesNotOpenAssociatedFiles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        sessions.refusesSaves = true
        let coordinator = try coordinatorWithOneTab(sessions: sessions, directory: directory)
        defer { coordinator.controllers.forEach { $0.window?.close() } }
        let url = directory.appendingPathComponent("second.md")
        try Data("# Second".utf8).write(to: url)
        let bytes = Data("source from pipe".utf8)
        let request = try CommandOpenRequest(paths: [url.path], stdin: CommandStdinDescriptor(bytes: bytes), wait: true)
        let mailbox = CommandReplyMailbox()
        try coordinator.makeCommandReceiver().submit(CommandValidatedInput(request: request, bytes: bytes),
                                                     subscriber: UUID(), mailbox: mailbox)
        try await waitForCommand { mailbox.snapshot?.isTerminal == true }
        #expect(coordinator.controllers.count == 1)
        #expect(mailbox.snapshot?.events == [.rejected(requestID: request.id, reason: .recoveryUnavailable)])
    }

    private func waitForCommand(_ predicate: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !predicate() {
            guard ContinuousClock.now < deadline else { throw CommandSocketError.timedOut }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

extension CommandStdinIntegrationTests {
    @Test(arguments: ["published", "unreadable", "partial", "replaced"])
    func uncertainPipePublicationRequiresAFreshExactAuthoritativeRead(_ observation: String) async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let store = fixture.store
        store.ambiguous = true
        let competingEpoch = UUID()
        var writes = 0
        store.afterWrite = { [unowned store] attempted in
            writes += 1
            simulateReadback(observation, of: attempted, in: store, competingEpoch: competingEpoch)
        }
        let bytes = Data("pipe\r\ncafe\u{301}".utf8)
        let request = try CommandOpenRequest(paths: [], stdin: CommandStdinDescriptor(bytes: bytes))
        let input = try CommandValidatedInput(request: request, bytes: bytes)
        let mailbox = try await submitForReadback(input, in: fixture)
        if observation != "published" {
            // Let any pending coordinator save complete before looking for
            // a second write over the uncertain or competing session.
            await fixture.coordinator.awaitScheduledSessionSaveForTesting()
        }
        #expect(writes == 1)
        #expect(fixture.coordinator.commandStdinStages.isEmpty)
        if observation == "published" {
            try #require(fixture.coordinator.controllers.count == 1)
            let owner = try #require(fixture.coordinator.controllers.first)
            #expect(owner.window?.isVisible == true)
            let live = try #require(owner.model.activeDocument)
            #expect(Data(live.text.utf8) == bytes)
            let restart = TabStore(sessionStore: store.base, recoveryBuffer: fixture.recovery)
            await restart.restoreSessionIfNeeded()
            let restored = try #require(restart.activeTab?.document)
            #expect(Data(restored.text.utf8) == bytes)
            #expect(mailbox.snapshot?.events == [.accepted(requestID: request.id, openedCount: 1, failures: [])])
            #expect(live.id == restored.id)
            #expect(live.recoveryEpoch == restored.recoveryEpoch)
        } else {
            #expect(mailbox.snapshot?.events == [.rejected(requestID: request.id, reason: .recoveryUnavailable)])
            #expect(fixture.coordinator.controllers.isEmpty)
            let saved = try #require(store.base.loadSession())
            #expect(saved.tabs.count == 1)
            if observation == "replaced" {
                #expect(saved.tabs.first?.documentRecoveryEpoch == competingEpoch)
            }
            if observation == "partial" || observation == "unreadable" {
                // Refusal cannot erase a write that actually reached its destination.
                store.observation = nil
                let restart = TabStore(sessionStore: store.base, recoveryBuffer: fixture.recovery)
                await restart.restoreSessionIfNeeded()
                let restored = try #require(restart.activeTab?.document)
                #expect(Data(restored.text.utf8) == bytes)
            }
        }
    }

    /// A fresh request finishes its handler only after the admission has
    /// published its answer. Recovery writes can still be in flight at the
    /// old polling deadline, before the session write under test even starts.
    /// An intervening save belongs inside the publication budget.
    private func submitForReadback(
        _ input: CommandValidatedInput, in fixture: Fixture,
        afterRecovery: (@MainActor (CommandReplyMailbox) async -> Void)? = nil
    ) async throws -> CommandReplyMailbox {
        let mailbox = CommandReplyMailbox()
        let coordinator = fixture.coordinator
        var recovered: ContinuousClock.Instant?
        coordinator.afterSessionRecoveryPersisted = {
            coordinator.afterSessionRecoveryPersisted = nil
            recovered = .now
            #expect(coordinator.commandStdinStages.count == 1)
            #expect(coordinator.commandStdinStages.first?.window?.isVisible == false)
            #expect(coordinator.saveTask == nil)
            #expect(mailbox.snapshot?.isTerminal != true)
            if let afterRecovery {
                await afterRecovery(mailbox)
                #expect(mailbox.snapshot?.events.isEmpty == true)
            }
        }

        let finished = AsyncStream.makeStream(of: Void.self)
        defer { finished.continuation.finish() }
        let start = ContinuousClock.now
        // Use the command acceptance ceiling once, including preparation.
        let deadline = start.advanced(by: .seconds(40))
        try fixture.receiver.submit(input, subscriber: UUID(), mailbox: mailbox) {
            finished.continuation.yield(())
        }
        let remaining = ContinuousClock.now.duration(to: deadline)
        guard remaining > .zero, await FolderSearchGate.waitForEntry(finished.stream, timeout: remaining) else {
            fixture.receiver.suspendAdmission()
            throw CommandSocketError.timedOut
        }
        let end = ContinuousClock.now
        let ready = try #require(recovered)
        let publication = ready.duration(to: end)
        print("stdin recovery \(start.duration(to: ready)), publication \(publication)")
        #expect(end < deadline)
        #expect(publication < .seconds(5))
        try #require(mailbox.snapshot?.isTerminal == true)
        return mailbox
    }

    /// Observe both verified writes before the hidden window is bound.
    /// A later save from showing the window must not mask either one.
    func submitWithAutosave(
        _ input: CommandValidatedInput, in fixture: Fixture
    ) async throws -> (CommandReplyMailbox, [WorkspaceSession]) {
        let store = fixture.store
        let coordinator = fixture.coordinator
        var attempts: [WorkspaceSession] = []
        var writes: [WorkspaceSession] = []
        store.beforeSave = { attempts.append($0) }
        defer {
            store.beforeSave = nil
            store.afterWrite = nil
        }
        let mailbox = try await submitForReadback(input, in: fixture) { reply in
            store.afterWrite = { [base = store.base] session in
                guard writes.count < 2 else { return }
                #expect(reply.snapshot?.events.isEmpty == true)
                #expect(coordinator.commandStdinStages.first?.window?.isVisible == false)
                #expect(base.loadSession() == session)
                writes.append(session)
            }
            let save = await coordinator.saveSessionResult(isAutosave: true)
            #expect(save.persisted)
            #expect(writes.count == 1)
            #expect(coordinator.commandStdinStages.first?.window?.isVisible == false)
        }
        #expect(writes.count == 2)
        #expect(Array(attempts.prefix(2)) == writes)
        #expect(attempts.last?.tabs.count == 2)
        return (mailbox, writes)
    }

    private func simulateReadback(
        _ observation: String, of attempted: WorkspaceSession, in store: Store, competingEpoch: UUID
    ) {
        switch observation {
        case "partial": store.observation = .partiallyReadable(attempted)
        case "unreadable": store.observation = .unreadable
        case "replaced":
            guard !attempted.tabs.isEmpty else {
                Issue.record("A refused hidden window triggered an empty session write")
                return
            }
            var other = attempted
            other.tabs[0].documentRecoveryEpoch = competingEpoch
            #expect(store.base.saveSessionVerified(other))
        default: break
        }
    }
}

extension CommandStdinIntegrationTests {
    enum VisibleSaveOrder: CaseIterable {
        case beforeSnapshot, resumedDuringAdmission, resumedAfterAdmission
    }

    @Test(arguments: ["competing", "unchanged", "absent"], VisibleSaveOrder.allCases)
    func refusedPipePreservesOnlySafePendingVisibleSaves(_ state: String, order: VisibleSaveOrder) async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let owner = try await draft(in: fixture)
        let coordinator = fixture.coordinator
        let store = fixture.store
        let visible = try #require(owner.model.activeDocument?.id)
        owner.updateTitleAndEditedState()
        await coordinator.cancelAndDrainScheduledSessionSaveForTermination()
        let other = try otherSession(in: fixture)
        if state == "unchanged" {
            try #require(store.base.saveSessionVerified(other))
        }
        let gate = Gate()
        defer { gate.release() }
        let pending = try await holdVisibleSave(coordinator, gate: gate, order: order)
        if order == .resumedDuringAdmission {
            coordinator.afterSessionRecoveryPersisted = { [weak coordinator] in
                coordinator?.afterSessionRecoveryPersisted = nil
                gate.release()
                await pending.value
            }
        }
        store.refuses = state != "competing"
        store.ambiguous = true
        store.afterWrite = { [unowned store] _ in
            #expect(store.base.saveSessionVerified(other))
        }
        try await expectRejectedCommand(in: fixture)
        store.afterWrite = nil
        store.refuses = false
        store.ambiguous = false
        gate.release()
        await pending.value
        await coordinator.awaitScheduledSessionSaveForTesting()
        let readback = store.base.loadSession()
        if state == "competing" {
            #expect(readback == other)
        } else {
            #expect(readback?.tabs.compactMap(\.untitledDocumentID) == [visible])
        }
        owner.model.tabStore.updateActiveDocument { $0.edited(text: "intentional later edit") }
        if state == "competing" {
            // The old handle is cancelled. A new edit still owns a refresh.
            owner.updateTitleAndEditedState()
        } else {
            coordinator.scheduleSaveSession()
        }
        await coordinator.awaitScheduledSessionSaveForTesting()
        #expect(store.base.loadSession()?.tabs.compactMap(\.untitledDocumentID) == [visible])
    }

    private func holdVisibleSave(
        _ coordinator: WindowCoordinator, gate: Gate, order: VisibleSaveOrder
    ) async throws -> Task<Void, Never> {
        let pending: Task<Void, Never>
        if order == .beforeSnapshot {
            // The original control holds just before capturing any document.
            pending = Task { @MainActor in
                await gate.pass()
                guard !Task.isCancelled else { return }
                _ = await coordinator.saveSessionResult(isAutosave: true)
            }
            coordinator.saveTask = pending
        } else {
            // The real writer has protected the visible draft but has
            // not yet listed it in the canonical session.
            coordinator.afterSessionRecoveryPersisted = { [weak coordinator] in
                coordinator?.afterSessionRecoveryPersisted = nil
                await gate.pass()
            }
            coordinator.scheduleSaveSession()
            pending = try #require(coordinator.saveTask)
        }
        try await wait { gate.entered }
        return pending
    }

    private func otherSession(in fixture: Fixture) throws -> WorkspaceSession {
        let url = fixture.directory.appendingPathComponent("other.md")
        try Data("different".utf8).write(to: url)
        let tab = TabRecord(id: UUID(), fileURL: url)
        return WorkspaceSession(tabs: [tab], activeTabID: tab.id)
    }

    private func expectRejectedCommand(in fixture: Fixture) async throws {
        let bytes = Data("unconfirmed".utf8)
        let request = try CommandOpenRequest(paths: [], stdin: CommandStdinDescriptor(bytes: bytes))
        let mailbox = CommandReplyMailbox()
        try fixture.receiver.submit(CommandValidatedInput(request: request, bytes: bytes),
                                    subscriber: UUID(), mailbox: mailbox)
        try await wait { mailbox.snapshot?.isTerminal == true }
        #expect(mailbox.snapshot?.events == [.rejected(requestID: request.id, reason: .recoveryUnavailable)])
        #expect(fixture.coordinator.controllers.count == 1)
        #expect(fixture.coordinator.commandStdinStages.isEmpty)
    }
}
