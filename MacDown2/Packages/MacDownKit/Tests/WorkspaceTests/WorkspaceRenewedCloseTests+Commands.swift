@testable import FileCore
import Foundation
import Testing
@testable import Workspace

extension WorkspaceRenewedCloseTests {
    @Test func closeWaitsForTheSaveAsDraftBeforeAdoptingItsFile() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("Before.md")
        let target = directory.appendingPathComponent("Contended.md")
        let bytes = Data("initial text\r\n".utf8)
        try bytes.write(to: file)
        try Data("target".utf8).write(to: target)
        let storage = directory.appendingPathComponent("Recovery")
        let buffer = RecoveryBuffer(recoveryDirectory: storage)
        let source = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let peer = try await FileDocument.create(fileURL: target, recoveryBuffer: buffer).load().edited(text: "peer")
        try #require(await peer.persistRecovery())
        let canonical = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let store = TabStore(sessionStore: canonical, recoveryBuffer: buffer)
        store.newTab(document: source)
        try #require(canonical.saveSessionVerified(store.currentSession()))
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        let latest = "a later edit e\u{301} 🪟\r\n"
        model.onSaveAsRecoveryFinalized = { [weak model] in
            #expect(await buffer.retireWithOutcome(for: source.id, epoch: source.recoveryEpoch).isAbsent)
            await model?.renewRecoveryLifetime(retiredFrom: source)
            store.updateActiveDocument { $0.edited(text: "first edit") }
        }
        await model.saveAs(to: target, expecting: source)
        try #require(model.awaitsCloseRenewal(source))
        try #require(model.activeDocument?.fileURL == file)
        try #require(!model.pendingSaveAsRecoveryContinuations.isEmpty)
        await model.retryRecoveryCleanup()
        #expect(model.activeDocument?.recoveryEpoch == source.recoveryEpoch)
        #expect(model.hasPendingRecoveryCleanup)
        #expect(model.lastError != nil)
        #expect(try await buffer.load(for: peer.id, epoch: peer.recoveryEpoch) == peer.text)
        store.updateActiveDocument { $0.edited(text: latest) }
        try #require(await buffer.retireWithOutcome(for: peer.id, epoch: peer.recoveryEpoch).isAbsent)
        await model.retryRecoveryCleanup()
        #expect(!model.saveRequiresWindow)
        #expect(model.activeDocument?.fileURL == target)
        #expect(try Data(contentsOf: target) == bytes)
        #expect(try Data(contentsOf: file) == bytes)
        let restored = TabStore(sessionStore: canonical, recoveryBuffer: RecoveryBuffer(recoveryDirectory: storage))
        await restored.restoreSessionIfNeeded()
        #expect(restored.activeDocument?.fileURL == target)
        #expect(restored.activeDocument?.text.utf8.elementsEqual(latest.utf8) == true)
    }

    @Test(arguments: [false, true])
    func aSaveAsAlreadyInFlightReleasesOnlyItsOwnCloseReservation(refuse: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("Source.md")
        let target = directory.appendingPathComponent("Target.md")
        let bytes = Data("while saving e\u{301}\r\n".utf8)
        try bytes.write(to: file)
        let buffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let source = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let canonical = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        store.newTab(document: source)
        try #require(canonical.saveSessionVerified(store.currentSession()))
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        model.setSaveAsSessionPublisher { !refuse && canonical.saveSessionVerified(store.currentSession()) }
        model.onSaveAsRecoveryFinalized = { [weak model] in
            #expect(await buffer.retireWithOutcome(for: source.id, epoch: source.recoveryEpoch).isAbsent)
            await model?.renewRecoveryLifetime(retiredFrom: source)
            #expect(model?.awaitsCloseRenewal(source) == true)
        }
        await model.saveAs(to: target, expecting: source)
        let successor = try #require(model.activeDocument)
        try #require(successor.fileURL == target)
        if refuse {
            #expect(model.awaitsCloseRenewal(source))
            #expect(canonical.loadSession()?.tabs.first?.documentRecoveryEpoch == source.recoveryEpoch)
            model.setSaveAsSessionPublisher { canonical.saveSessionVerified(store.currentSession()) }
            await model.retryRecoveryCleanup()
        }
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(!model.saveRequiresWindow)
        #expect(canonical.loadSession()?.tabs.first?.documentRecoveryEpoch == successor.recoveryEpoch)
        #expect(try Data(contentsOf: target) == bytes)
        #expect(try Data(contentsOf: file) == bytes)
        #expect(try await buffer.pendingMigrations().isEmpty)
    }

    @Test func aSecondRetirementCannotReplaceTheReservationBeingInstalled() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let first = try await FileDocument.create(recoveryBuffer: buffer).edited(text: "first")
        let later = first.edited(text: "later e\u{301}\r\n")
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        store.newTab(document: later)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        try #require(await buffer.retireWithOutcome(for: first.id, epoch: first.recoveryEpoch).isAbsent)
        // The first call is suspended between placing the reservation
        // and receiving the new key. The second sees a more recent edit.
        let held = PendingRecoveryCleanupAction.reserveClose(for: first)
        model.registerPendingRecovery(held)
        model.isReplayingRecovery = true
        await model.renewRecoveryLifetime(retiredFrom: later)
        model.isReplayingRecovery = false
        let pending = try #require(model.pendingRecoveryCleanupActions.first)
        #expect(pending == held && pending.hasSamePayload(as: held))
        #expect(model.pendingRecoveryCleanupActions.count == 1)
        model.setSaveAsSessionPublisher { true }
        await model.retryRecoveryCleanup()
        let live = try #require(model.activeDocument)
        #expect(live.recoveryEpoch != first.recoveryEpoch)
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(try await buffer.load(for: live.id, epoch: live.recoveryEpoch)?.utf8
            .elementsEqual(later.text.utf8) == true)
    }

    @Test(arguments: ["ready", "cancel", "changed", "other tab", "refuse"])
    func oneSaveAsCanFinishThePendingCloseReservation(_ outcome: String) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("Waiting.md")
        let destination = directory.appendingPathComponent("Chosen.md")
        try Data("untouched".utf8).write(to: file)
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let original = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let peer = original.edited(text: "held by peer")
        try #require(await peer.persistRecovery())
        let tab = try await original.withReplacementRecoveryLifetime(buffer.mintRecoveryEpoch())
        let panel = CountingDestination(outcome == "cancel" ? nil : destination)
        let model = try await retainedTab(tab, directory: directory, panel: panel)
        let store = model.tabStore
        let owner = try #require(store.activeTabID)
        let text = "chosen cafe\u{301} 🙂\r\n"
        store.updateActiveDocument { $0.edited(text: text) }
        await model.saveAs()
        #expect(await panel.requests == 0)
        #expect(model.hasPendingRecoveryCleanup)
        #expect(try await buffer.load(for: peer.id, epoch: peer.recoveryEpoch) == peer.text)
        try #require(await buffer.retireWithOutcome(for: peer.id, epoch: peer.recoveryEpoch).isAbsent)
        let other = try await FileDocument.create(recoveryBuffer: buffer)
        model.setSaveAsSessionPublisher {
            switch outcome {
            case "changed": store.updateActiveDocument { $0.edited(text: text + "later") }
            case "other tab": store.newTab(document: other)
            case "refuse": return false
            default: break
            }
            return true
        }
        await model.saveAs()
        let retained = try #require(store.tabs.first { $0.id == owner }?.document)
        #expect(try Data(contentsOf: file) == Data("untouched".utf8))
        #expect(model.saveAsAdmissions.isEmpty)
        #expect(!model.isReplayingRecovery)
        #expect(model.hasPendingRecoveryCleanup == (outcome == "refuse"))
        #expect(await panel.requests == (outcome == "ready" || outcome == "cancel" ? 1 : 0))
        if outcome == "ready" {
            try #require(retained.fileURL == destination && retained.state == .clean)
            #expect(try Data(contentsOf: destination) == Data(text.utf8))
        } else {
            #expect(!FileManager.default.fileExists(atPath: destination.path))
            #expect(retained.state == .dirty)
            #expect(retained.text.utf8.elementsEqual((outcome == "changed" ? text + "later" : text).utf8))
        }
    }

    @Test(arguments: [false, true])
    func clearingAnEncodingFailureRestoresOnlyThePendingCloseRetry(dismiss: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("Encoding.md")
        try Data("saved".utf8).write(to: file)
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let document = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let model = try await retainedTab(document, directory: directory)
        model.setSaveAsSessionPublisher { true }
        model.tabStore.updateActiveDocument { $0.edited(text: "日本語\r\n") }
        let before = model.errorRevision
        _ = await model.saveWithoutDestinationPrompt(encoding: .init(encoding: .isoLatin1, bom: .none))
        model.clearLastError(ifUnchangedSince: before)
        guard case .textNotRepresentable = model.lastError else {
            Issue.record("A newer save failure must remain visible")
            return
        }
        #expect(try Data(contentsOf: file) == Data("saved".utf8))
        if dismiss {
            model.dismissLastError()
        } else {
            await model.save()
        }
        #expect(model.saveRequiresWindow && model.hasPendingRecoveryCleanup)
        #expect(try Data(contentsOf: file) == Data((dismiss ? "saved" : "日本語\r\n").utf8))
        if case .recoveryCleanupRequired = model.lastError {} else {
            Issue.record("The pending close can no longer be retried")
        }
        await model.retryRecoveryCleanup()
        #expect(!model.saveRequiresWindow && model.lastError == nil)
        #expect(model.activeDocument?.text.utf8.elementsEqual("日本語\r\n".utf8) == true)
    }
}

private actor CountingDestination: FilePanelProviding {
    private(set) var requests = 0
    private let destination: URL?
    init(_ destination: URL?) {
        self.destination = destination
    }

    func chooseFile() async -> URL? {
        nil
    }

    func chooseFolder() async -> URL? {
        nil
    }

    func chooseSaveLocation(defaultName _: String, format _: FileFormat) async -> URL? {
        requests += 1
        return destination
    }
}
