import AppSettings
import CommandBridge
import FileCore
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import Testing
import Themes
@testable import Workspace

@MainActor
struct CommandStdinIntegrationTests {
    @MainActor final class Store: WorkspaceSessionStoring {
        let base: WorkspaceSessionStore
        var refuses = false
        var ambiguous = false
        var observation: WorkspaceSessionAdmission?
        var afterWrite: ((WorkspaceSession) -> Void)?

        func inspectSession() -> WorkspaceSessionAdmission {
            observation ?? base.inspectSession()
        }

        var beforeSave: ((WorkspaceSession) -> Void)?
        init(url: URL) {
            base = WorkspaceSessionStore(fileURL: url)
        }

        func loadSession() -> WorkspaceSession? {
            base.loadSession()
        }

        func saveSession(_ session: WorkspaceSession) {
            _ = saveSessionVerified(session)
        }

        func saveSessionVerified(_ session: WorkspaceSession) -> Bool {
            beforeSave?(session)
            guard !refuses, base.saveSessionVerified(session) else { return false }
            afterWrite?(session)
            return !ambiguous
        }
    }

    @MainActor struct Fixture {
        let directory: URL
        let defaultsName: String
        let coordinator: WindowCoordinator
        let store: Store
        let recovery: RecoveryBuffer
        let receiver: CommandApplicationReceiver

        init() throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            defaultsName = "test.command-stdin." + UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: defaultsName))
            store = Store(url: directory.appendingPathComponent("session.json"))
            recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("recovery"))
            let preferences = FileTreePreferences(store: UserDefaultsFileTreePreferenceStore(defaults: defaults))
            coordinator = WindowCoordinator(
                sessionStore: store, recoveryBuffer: recovery,
                themeController: ThemeController(preferenceStore: UserDefaultsThemePreferenceStore(defaults: defaults)),
                grammarRegistry: GrammarRegistry(), fileTreePreferences: preferences,
                recentFolderRoots: RecentFolderRoots(preferences: preferences),
                recentFileDocuments: RecentFileDocuments(preferences: preferences),
                appSettings: AppSettingsModel(store: UserDefaultsAppSettingsStore(defaults: defaults)),
                workspaceStateStore: WorkspaceStateStore(defaults: defaults)
            )
            receiver = coordinator.makeCommandReceiver()
        }

        func close() {
            store.beforeSave = nil
            coordinator.afterSessionRecoveryPersisted = nil
            (coordinator.controllers + coordinator.commandStdinStages).forEach { $0.window?.close() }
            coordinator.saveTask?.cancel()
            UserDefaults.standard.removePersistentDomain(forName: defaultsName)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    @Test func acknowledgementFollowsHiddenRecoveryAndCanonicalPublication() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let bytes = Data([0xEF, 0xBB, 0xBF]) + Data("\u{FEFF}author\r\nlast\r".utf8)
        fixture.store.beforeSave = { session in
            #expect(fixture.coordinator.controllers.isEmpty)
            #expect(fixture.coordinator.commandStdinStages.count == 1)
            #expect(fixture.coordinator.commandStdinStages.first?.window?.isVisible == false)
            #expect(session.tabs.first?.untitledDocumentID != nil)
        }
        let request = try CommandOpenRequest(paths: [], stdin: CommandStdinDescriptor(bytes: bytes), wait: true)
        let mailbox = CommandReplyMailbox()
        try fixture.receiver.submit(CommandValidatedInput(request: request, bytes: bytes),
                                    subscriber: UUID(), mailbox: mailbox)
        try await wait { mailbox.snapshot?.events.isEmpty == false }
        fixture.store.beforeSave = nil
        let controller = try #require(fixture.coordinator.controllers.first)
        let document = try #require(controller.model.activeDocument)
        #expect(fixture.coordinator.commandStdinStages.isEmpty)
        #expect(document.state == .dirty)
        #expect(document.text.utf8.elementsEqual("\u{FEFF}author\r\nlast\r".utf8))
        #expect(document.encoding.bom == .utf8)
        let record = try #require(fixture.store.base.loadSession()?.tabs.first)
        #expect(record.untitledDocumentID == document.id)
        #expect(record.documentRecoveryEpoch == document.recoveryEpoch)
        #expect(record.encoding == document.encoding)
        let recovered = try #require(try await fixture.recovery.load(for: document.id, epoch: document.recoveryEpoch))
        #expect(recovered.utf8.elementsEqual(document.text.utf8))
        #expect(mailbox.snapshot?.events == [.accepted(requestID: request.id, openedCount: 1, failures: [])])

        let logicalLifetime = controller.commandDocumentLifetime
        let destination = fixture.directory.appendingPathComponent("saved.md")
        await controller.model.saveAs(to: destination, expecting: document)
        #expect(try Data(contentsOf: destination) == bytes)
        #expect(controller.commandDocumentLifetime == logicalLifetime)
        #expect(mailbox.snapshot?.isTerminal == false)
        controller.window?.close()
        #expect(mailbox.snapshot?.isTerminal == true)
    }

    @Test func failedCanonicalPublicationNeverExposesOrAcknowledgesTheStage() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        fixture.store.refuses = true
        var captured: TabRecord?
        fixture.store.beforeSave = { captured = $0.tabs.first }
        let bytes = Data("keep authored source".utf8)
        let request = try CommandOpenRequest(paths: [], stdin: CommandStdinDescriptor(bytes: bytes), wait: true)
        let mailbox = CommandReplyMailbox()
        try fixture.receiver.submit(CommandValidatedInput(request: request, bytes: bytes),
                                    subscriber: UUID(), mailbox: mailbox)
        try await wait { mailbox.snapshot?.isTerminal == true }
        #expect(fixture.coordinator.controllers.isEmpty)
        #expect(fixture.coordinator.commandStdinStages.isEmpty)
        #expect(fixture.store.base.loadSession() == nil)
        #expect(mailbox.snapshot?.events == [.rejected(requestID: request.id, reason: .recoveryUnavailable)])
        let record = try #require(captured)
        let identity = try #require(record.untitledDocumentID)
        let epoch = try #require(record.documentRecoveryEpoch)
        let retained = try #require(try await fixture.recovery.load(for: identity, epoch: epoch))
        #expect(retained.utf8.elementsEqual("keep authored source".utf8))
    }

    @Test func emptyStdinIsDirtyAndRestoresThroughTheOrdinarySessionReader() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let request = try CommandOpenRequest(paths: [], stdin: CommandStdinDescriptor(bytes: Data()))
        let mailbox = CommandReplyMailbox()
        try fixture.receiver.submit(CommandValidatedInput(request: request, bytes: Data()),
                                    subscriber: UUID(), mailbox: mailbox)
        try await wait { mailbox.snapshot?.isTerminal == true }
        let document = try #require(fixture.coordinator.controllers.first?.model.activeDocument)
        #expect(document.state == .dirty)
        #expect(document.text.isEmpty)
        let restarted = TabStore(sessionStore: WorkspaceSessionStore(fileURL: fixture.directory
                                     .appendingPathComponent("session.json")),
        recoveryBuffer: RecoveryBuffer(recoveryDirectory: fixture.directory
            .appendingPathComponent("recovery")))
        await restarted.restoreSessionIfNeeded()
        let restored = try #require(restarted.activeTab?.document)
        #expect(restored.id == document.id)
        #expect(restored.recoveryEpoch == document.recoveryEpoch)
        #expect(restored.state == .dirty)
        #expect(restored.text.isEmpty)
    }

    @MainActor final class Gate {
        var entered = false
        private var continuation: CheckedContinuation<Void, Never>?
        func pass() async {
            entered = true
            await withCheckedContinuation { continuation = $0 }
        }

        func release() {
            continuation?.resume(); continuation = nil
        }
    }

    @Test func anOlderAutosaveCannotEraseTheAdmittedStdinReference() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let gate = Gate()
        defer { gate.release() }
        var passes = 0
        fixture.coordinator.afterSessionRecoveryPersisted = {
            passes += 1
            if passes == 1 {
                await gate.pass()
            }
        }
        let older = Task { @MainActor in await fixture.coordinator.saveSessionResult(isAutosave: true) }
        try await wait { gate.entered }
        let bytes = Data("new authored stdin".utf8)
        let request = try CommandOpenRequest(paths: [], stdin: CommandStdinDescriptor(bytes: bytes))
        let mailbox = CommandReplyMailbox()
        try fixture.receiver.submit(CommandValidatedInput(request: request, bytes: bytes),
                                    subscriber: UUID(), mailbox: mailbox)
        try await wait { mailbox.snapshot?.isTerminal == true }
        let document = try #require(fixture.coordinator.controllers.first?.model.activeDocument)
        gate.release()
        _ = await older.value
        let record = try #require(fixture.store.base.loadSession()?.tabs.first)
        #expect(record.untitledDocumentID == document.id)
        #expect(record.documentRecoveryEpoch == document.recoveryEpoch)
        #expect(fixture.store.base.loadSession()?.tabs.count == 1)
    }

    func wait(_ predicate: @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !predicate() {
            guard ContinuousClock.now < deadline else { throw CommandSocketError.timedOut }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

extension CommandStdinIntegrationTests {
    func draft(in fixture: Fixture, text: String = "draft\r\n🦋") async throws -> WindowController {
        let coordinator = fixture.coordinator
        coordinator.newDocument()
        let owner = try #require(coordinator.controllers.last)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        owner.model.tabStore.updateActiveDocument { $0.edited(text: text) }
        await coordinator.cancelAndDrainScheduledSessionSaveForTermination()
        try #require(owner.model.activeDocument?.text.utf8.elementsEqual(text.utf8) == true)
        return owner
    }

    @Test func saveAsOpenDuringRecoveryHasOneDocumentOwner() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let coordinator = fixture.coordinator
        let owner = try await draft(in: fixture)
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.directory.appendingPathComponent("published.md")
        let gate = Gate()
        defer { gate.release() }
        owner.model.onSaveAsRecoveryFinalized = { await gate.pass() }
        let save = Task { @MainActor in await owner.model.saveAs(to: destination, expecting: source) }
        try await wait { gate.entered }
        try #require(try Data(contentsOf: destination) == Data(source.text.utf8))
        try #require(owner.model.activeDocument?.fileURL == nil)
        let opening = Task { @MainActor in await coordinator.openDocument(at: destination) }
        try await wait { coordinator.documentHandoffs.hasWaitingReader || coordinator.controllers.count > 1 }
        #expect(coordinator.controllers.count == 1)
        gate.release()
        await save.value
        await opening.value
        let saved = await coordinator.saveSessionForTermination()
        #expect(saved.persisted)
        #expect(coordinator.controllers.count == 1)
        #expect(coordinator.controllerForDocument(url: destination) === owner)
        #expect(fixture.store.loadSession()?.tabs.count == 1)
        #expect(owner.model.activeDocument?.fileURL == destination)
        #expect(try Data(contentsOf: destination) == Data(source.text.utf8))
    }

    @Test func saveAsOpenAlreadyReadingRetainsTheOriginalDestination() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let coordinator = fixture.coordinator
        let owner = try await draft(in: fixture)
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.directory.appendingPathComponent("prior.md")
        let bytes = Data("original\r\n".utf8)
        try bytes.write(to: destination)
        let gate = Gate()
        defer { gate.release() }
        coordinator.afterFolderSearchFileLoad = { await gate.pass() }
        let opening = Task { @MainActor in
            await coordinator.openDocument(at: destination, shouldContinue: { true })
        }
        try await wait { gate.entered }
        await owner.model.saveAs(to: destination, expecting: source)
        gate.release()
        await opening.value
        #expect(owner.model.activeDocument?.fileURL == nil)
        #expect(owner.model.activeDocument?.text == source.text)
        if case .destinationOpenInAnotherWindow = owner.model.lastError {
            // An admitted reader owns the file until it publishes or fails.
        } else {
            Issue.record("Save As replaced a destination whose reader was still opening")
        }
        #expect(try Data(contentsOf: destination) == bytes)
        #expect(coordinator.controllers.count == 2)
        let reader = try #require(coordinator.controllerForDocument(url: destination))
        #expect(reader !== owner && reader.model.activeDocument?.text == "original\r\n")
    }

    @Test func rejectedPipeMustNotReappearAfterQuit() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let coordinator = fixture.coordinator
        var sessions: [WorkspaceSession] = []
        fixture.store.beforeSave = { sessions.append($0) }
        var quitPersisted = false
        coordinator.afterSessionRecoveryPersisted = {
            coordinator.afterSessionRecoveryPersisted = nil
            fixture.receiver.suspendAdmission()
            quitPersisted = await coordinator.saveSessionForTermination().persisted
        }
        let bytes = Data("rejected pipe\r\n".utf8)
        let request = try CommandOpenRequest(paths: [], stdin: CommandStdinDescriptor(bytes: bytes), wait: true)
        let mailbox = CommandReplyMailbox()
        try fixture.receiver.submit(CommandValidatedInput(request: request, bytes: bytes),
                                    subscriber: UUID(), mailbox: mailbox)
        try await wait { mailbox.snapshot?.isTerminal == true }
        #expect(quitPersisted)
        #expect(mailbox.snapshot?.events == [.rejected(requestID: request.id, reason: .recoveryUnavailable)])
        #expect(coordinator.controllers.isEmpty && coordinator.commandStdinStages.isEmpty)
        #expect(!sessions.isEmpty && sessions.allSatisfy(\.tabs.isEmpty))
        let restarted = TabStore(sessionStore: fixture.store, recoveryBuffer: fixture.recovery)
        await restarted.restoreSessionIfNeeded()
        #expect(!restarted.tabs.contains { $0.document.text == "rejected pipe\r\n" })
    }
}

extension CommandStdinIntegrationTests {
    @Test func saveAsOpenIsExclusiveAcrossAliasesAndReleasesOnFailure() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let coordinator = fixture.coordinator
        let writer = try await draft(in: fixture)
        let rival = try await draft(in: fixture, text: "other")
        let destination = fixture.directory.appendingPathComponent("written.md")
        let alias = fixture.directory.appendingPathComponent("alias.md")
        let source = try #require(writer.model.activeDocument)
        let other = try #require(rival.model.activeDocument)
        let invalid = fixture.directory.appendingPathComponent("missing/draft.md")
        await rival.model.saveAs(to: invalid, expecting: other)
        try #require(!FileManager.default.fileExists(atPath: invalid.path))
        #expect(!coordinator.documentHandoffs.contains(invalid))
        let gate = Gate()
        defer { gate.release() }
        writer.model.onSaveAsRecoveryFinalized = { await gate.pass() }
        let save = Task { @MainActor in await writer.model.saveAs(to: destination, expecting: source) }
        try await wait { gate.entered }
        try FileManager.default.linkItem(at: destination, to: alias)
        await rival.model.saveAs(to: alias, expecting: other)
        gate.release()
        await save.value
        #expect(try Data(contentsOf: alias) == Data(source.text.utf8))
        #expect(try Data(contentsOf: destination) == Data(source.text.utf8))
        #expect(rival.model.activeDocument?.fileURL == nil && rival.model.activeDocument?.text == other.text)
        if case .destinationOpenInAnotherWindow = rival.model.lastError {
        } else {
            Issue.record("Rival Save As must respect a hard-link alias of the new file")
        }
        #expect(!coordinator.documentHandoffs.contains(destination))
    }

    @Test func admittedPipeAloneCanPublishItsStageAfterInterveningAutosave() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let coordinator = fixture.coordinator
        let owner = try await draft(in: fixture)
        let old = try #require(owner.model.activeDocument)
        // Settle the visible document's startup observations. The explicit
        // intervening autosave below must run during hidden admission.
        owner.updateTitleAndEditedState()
        await coordinator.awaitScheduledSessionSaveForTesting()
        var sessions: [WorkspaceSession] = []
        fixture.store.beforeSave = { sessions.append($0) }
        let bytes = Data("accepted pipe".utf8)
        let request = try CommandOpenRequest(paths: [], stdin: CommandStdinDescriptor(bytes: bytes))
        let input = try CommandValidatedInput(request: request, bytes: bytes)
        let mailbox = try await submitForReadback(input, in: fixture) {
            let save = await coordinator.saveSessionResult(isAutosave: true)
            #expect(save.persisted)
            #expect(sessions.count == 1)
            #expect(coordinator.commandStdinStages.first?.window?.isVisible == false)
        }
        // Restoring or showing the window can legitimately write the session again.
        #expect(sessions.count >= 2)
        #expect(mailbox.snapshot?.events == [.accepted(requestID: request.id, openedCount: 1, failures: [])])
        #expect(sessions.first?.tabs.compactMap(\.untitledDocumentID) == [old.id])
        #expect(sessions.last?.tabs.count == 2)
        #expect(coordinator.controllers.count == 2 && coordinator.commandStdinStages.isEmpty)
        let live = coordinator.controllers.compactMap(\.model.activeDocument)
        let pipe = try #require(live.first { $0.id != old.id })
        #expect(pipe.text.utf8.elementsEqual(bytes))
        let publication = try #require(sessions.dropFirst().first)
        #expect(Set(publication.tabs.compactMap(\.untitledDocumentID)) == [old.id, pipe.id])
        let restarted = TabStore(sessionStore: fixture.store, recoveryBuffer: fixture.recovery)
        await restarted.restoreSessionIfNeeded()
        #expect(Set(restarted.tabs.map(\.document.text)) == [old.text, "accepted pipe"])
        let drafts = restarted.tabs.map(\.document)
        #expect(drafts.count == 2)
        #expect(drafts.contains { $0.id == old.id && $0.text.utf8.elementsEqual(old.text.utf8) })
        #expect(drafts.contains { $0.id == pipe.id && $0.text.utf8.elementsEqual(bytes) })
    }
}
