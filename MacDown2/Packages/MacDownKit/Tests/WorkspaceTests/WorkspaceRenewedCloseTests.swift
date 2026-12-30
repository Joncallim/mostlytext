@testable import FileCore
import Foundation
import Testing
@testable import Workspace

@MainActor
struct WorkspaceRenewedCloseTests {
    @Test(arguments: [false, true])
    func aFailedCloseKeepsTheLastPublishedSessionUsable(editedAfterFailure: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let storage = directory.appendingPathComponent("Recovery")
        let file = directory.appendingPathComponent("Gone.md")
        try Data("before".utf8).write(to: file)
        let buffer = RecoveryBuffer(recoveryDirectory: storage)
        let source = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())

        // The native window's private store is not the coordinator's session.
        let path = directory.appendingPathComponent("canonical.json")
        let canonical = WorkspaceSessionStore(fileURL: path)
        try #require(canonical.saveSessionVerified(store.currentSession()))
        let frozen = try Data(contentsOf: path)
        let old = await buffer.recoveryLocation(for: source.id, epoch: source.recoveryEpoch)
        let marker = old.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
        let failure = await buffer.retireWithOutcome(for: source.id, epoch: source.recoveryEpoch)
        try #require(!failure.isAbsent)
        await model.keepOpenAfterFailedRetirement(source, outcome: failure)
        try FileManager.default.removeItem(at: file)
        let replacement = try #require(model.activeDocument)
        try #require(replacement.recoveryEpoch != source.recoveryEpoch)
        let missing = replacement.markingBackingUnavailable(.missingOrMoved)
        let live = editedAfterFailure ? missing.edited(text: "cafe\u{301} 日本語\r\n") : missing
        store.updateActiveDocument { _ in live }
        try #require(await live.persistRecovery())

        try await restore(canonical, from: storage, expecting: live)
        try FileManager.default.removeItem(at: marker)
        model.setSaveAsSessionPublisher { false }
        await model.retryRecoveryCleanup()
        #expect(model.hasPendingRecoveryCleanup)
        #expect(try Data(contentsOf: path) == frozen)
        try await restore(canonical, from: storage, expecting: live)
        model.setSaveAsSessionPublisher { canonical.saveSessionVerified(store.currentSession()) }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(try await buffer.pendingMigrations().isEmpty)
        #expect(canonical.loadSession()?.tabs.first?.documentRecoveryEpoch == live.recoveryEpoch)
        try await restore(canonical, from: storage, expecting: live)
    }

    private func restore(
        _ canonical: WorkspaceSessionStore, from storage: URL, expecting live: FileDocument
    ) async throws {
        let frozen = try #require(canonical.loadSession())
        let reader = RecoveryBuffer(recoveryDirectory: storage)
        let snapshot = try await SessionRecovery(session: frozen, buffer: reader)
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: reader)
        await store.restoreSessionIfNeeded(using: snapshot)
        #expect(store.activeDocument?.recoveryEpoch == live.recoveryEpoch)
        #expect(store.activeDocument?.state == .dirty)
        #expect(store.activeDocument?.text.utf8.elementsEqual(live.text.utf8) == true)
    }

    @Test func cleanRetryPublishesBeforeTheFirstEditWithoutCreatingARedirect() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let document = try await FileDocument.create(recoveryBuffer: buffer)
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        store.newTab(document: document)
        let panel = FakeFilePanelProvider()
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore(), panel: panel)
        let old = await buffer.recoveryLocation(for: document.id, epoch: document.recoveryEpoch)
        let marker = old.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
        let failure = await buffer.retireWithOutcome(for: document.id, epoch: document.recoveryEpoch)
        try #require(!failure.isAbsent)
        await model.keepOpenAfterFailedRetirement(document, outcome: failure)
        let live = try #require(model.activeDocument)
        try #require(live.recoveryEpoch != document.recoveryEpoch)
        #expect(!model.canChangeFileIdentity)
        let cannotUse = directory.appendingPathComponent("NeverAsked.md")
        panel.nextSaveURL = cannotUse
        model.setSaveAsSessionPublisher { false }
        await model.saveAs()
        #expect(panel.nextSaveURL == cannotUse && model.hasPendingRecoveryCleanup)
        #expect(!FileManager.default.fileExists(atPath: cannotUse.path))
        #expect(await !model.finishPriorPublication(for: live))
        #expect(try await buffer.load(for: document.id) == nil)
        try FileManager.default.removeItem(at: marker)
        let canonical = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("canonical.json"))
        model.setSaveAsSessionPublisher { canonical.saveSessionVerified(store.currentSession()) }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup && model.canChangeFileIdentity)
        #expect(canonical.loadSession()?.tabs.first?.documentRecoveryEpoch == live.recoveryEpoch)
        #expect(try await buffer.load(for: document.id) == nil)
        let first = live.edited(text: "first")
        #expect(await first.persistRecovery())
        #expect(try await buffer.pendingMigrations().isEmpty)
        #expect(try await buffer.load(for: document.id, epoch: document.recoveryEpoch) == nil)
        #expect(try await buffer.load(for: live.id, epoch: live.recoveryEpoch) == "first")
    }

    @Test(arguments: ["none", "typing", "further edit"])
    func reservationRefusalStaysRetryableUntilThePreviousOwnerLetsGo(_ overlap: String) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let file = directory.appendingPathComponent("Shared.md")
        try Data("saved".utf8).write(to: file)
        let original = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let other = original.edited(text: "do not replace")
        try #require(await other.persistRecovery())
        let document = try await original.withReplacementRecoveryLifetime(buffer.mintRecoveryEpoch())
        let model = try await retainedTab(document, directory: directory)
        model.setSaveAsSessionPublisher { true }
        await model.retryRecoveryCleanup()
        #expect(model.hasPendingRecoveryCleanup)
        #expect(await other.persistRecovery())
        let latest = "second tab 日本語\r\n"
        if overlap != "none" {
            let merged = document.edited(text: overlap == "typing" ? latest : "typing during Save")
            model.tabStore.updateActiveDocument { _ in merged }
            try #require(await !merged.persistRecovery())
            model.registerPendingRecovery(.persist(for: merged))
        }
        if overlap != "typing" {
            model.tabStore.updateActiveDocument { $0.edited(text: latest) }
        }
        await model.retryRecoveryCleanup()
        #expect(model.hasPendingRecoveryCleanup)
        #expect(try await buffer.load(for: other.id, epoch: other.recoveryEpoch) == other.text)
        try #require(await buffer.retireWithOutcome(for: other.id, epoch: other.recoveryEpoch).isAbsent)
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        let renewed = try #require(model.activeDocument)
        #expect(renewed.recoveryEpoch != document.recoveryEpoch && renewed.text == latest)
        #expect(await renewed.persistRecovery())
        #expect(try Data(contentsOf: file) == Data("saved".utf8))
    }

    @Test(arguments: ["removal", "same persist", "later persist"])
    func aLaterSaveCannotRotateThePairedDestinationOnRefusedPublication(_ kind: String) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let path = directory.appendingPathComponent("Source.md")
        try Data("on disk".utf8).write(to: path)
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let document = try await FileDocument.create(fileURL: path, recoveryBuffer: buffer).load()
        let model = try await retainedTab(document, directory: directory)
        let replacement = try #require(model.activeDocument)
        // An in-place save can owe either removal of this exact revision,
        // or persistence of typing that arrived while the writer was busy.
        let edited = replacement.edited(text: "edited during save")
        model.registerPendingRecovery(kind == "removal" ? .remove(for: replacement) : .persist(for: edited))
        let live = kind == "same persist" ? edited : edited.edited(text: "latest\r\n")
        model.tabStore.updateActiveDocument { _ in live }
        try #require(await live.persistRecovery())
        model.setSaveAsSessionPublisher { false }
        await model.retryRecoveryCleanup()
        #expect(model.hasPendingRecoveryCleanup)
        #expect(model.activeDocument?.recoveryEpoch == live.recoveryEpoch)
        let reader = RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await reader.load(for: document.id, epoch: document.recoveryEpoch) == live.text)
        model.setSaveAsSessionPublisher { true }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(model.activeDocument?.recoveryEpoch == live.recoveryEpoch)
        #expect(try await buffer.load(for: live.id, epoch: live.recoveryEpoch) == live.text)
    }

    func retainedTab(
        _ document: FileDocument, directory _: URL, panel: (any FilePanelProviding)? = nil
    ) async throws -> WorkspaceModel {
        let buffer = document.recoveryBuffer
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        store.newTab(document: document)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore(), panel: panel)
        let old = await buffer.recoveryLocation(for: document.id, epoch: document.recoveryEpoch)
        let marker = old.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
        try FileManager.default.createDirectory(at: marker, withIntermediateDirectories: true)
        let failure = await buffer.retireWithOutcome(for: document.id, epoch: document.recoveryEpoch)
        try #require(!failure.isAbsent)
        await model.keepOpenAfterFailedRetirement(document, outcome: failure)
        try FileManager.default.removeItem(at: marker)
        return model
    }

    @Test(arguments: [false, true])
    func anOlderSavedOwnerDoesNotBlockACleanReopen(adopted: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let id = "file:///fixtures/finder.md"
        let previous = RecoveryBuffer(recoveryDirectory: directory)
        let old = try await previous.mintRecoveryEpoch()
        try #require(try await previous.saveCurrentLifetime(content: "saved", for: id, version: 1, epoch: old))
        try #require(await previous.removeWithOutcome(for: id, version: 2, epoch: old).isAbsent)
        // A clean record can be adopted and then omitted on a Finder launch.
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        if adopted {
            await buffer.adoptRecoveryEpoch(old)
        }
        let source = try await FileDocument.create(recoveryBuffer: buffer, documentID: id)
        let model = try await retainedTab(source, directory: directory)
        let edit = try #require(model.activeDocument).edited(text: "new in Finder")
        model.tabStore.updateActiveDocument { _ in edit }
        #expect(await edit.persistRecovery())
        let reader = RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await reader.load(for: id, epoch: source.recoveryEpoch) == edit.text)
        model.setSaveAsSessionPublisher { true }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(try await !buffer.saveCurrentLifetime(content: "stale", for: id, version: 3, epoch: old))
        #expect(try await buffer.load(for: id, epoch: edit.recoveryEpoch) == edit.text)
    }
}

extension WorkspaceRenewedCloseTests {
    @Test(arguments: [false, true])
    func retryWaitsForTheRealSaveToReportItsResult(fails: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("Shared.md")
        try Data("prior".utf8).write(to: url)
        let barrier = SavePublicationBarrier()
        defer { barrier.cancelAndAllowPublication() }
        let (model, peer) = try await waitingTabs(url, barrier: barrier, fails: fails)
        let tab = try #require(model.activeDocument)
        let buffer = tab.recoveryBuffer
        model.tabStore.updateActiveDocument { $0.edited(text: "café") }
        let chosen = FileEncodingMetadata(encoding: .utf8, bom: .utf8)
        let save = Task { await model.saveWithoutDestinationPrompt(encoding: chosen) }
        guard await waitForSignal(
            timeout: .seconds(30), wait: { await barrier.waitForFirstPublication() },
            onTimeout: { barrier.cancelWaiters() }
        ) else {
            Issue.record("The real save never reached publication")
            return
        }
        model.tabStore.updateActiveDocument { $0.edited(text: "café more\r\n") }
        try #require(await buffer.retireWithOutcome(for: peer.id, epoch: peer.recoveryEpoch).isAbsent)
        await model.retryRecoveryCleanup()
        #expect(model.isSavingActiveDocument && model.hasPendingRecoveryCleanup)
        #expect(model.activeDocument?.recoveryEpoch == tab.recoveryEpoch)
        barrier.allowPublication()
        _ = await save.value
        let saved = try #require(model.activeDocument)
        #expect(saved.text == "café more\r\n")
        if fails {
            #expect(try Data(contentsOf: url) == Data("prior".utf8))
            guard case .saveFailed = model.lastError else {
                Issue.record("The writer's refusal disappeared")
                return
            }
        } else {
            #expect(try Data(contentsOf: url) == Data([0xEF, 0xBB, 0xBF]) + Data("café".utf8))
            #expect(saved.encoding == chosen)
        }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup && !model.isSavingActiveDocument)
        let renewed = try #require(model.activeDocument)
        #expect(renewed.recoveryEpoch != tab.recoveryEpoch)
        #expect(try await buffer.load(for: renewed.id, epoch: renewed.recoveryEpoch) == renewed.text)
        if !fails {
            await model.save()
            #expect(model.activeDocument?.state == .clean)
            #expect(try Data(contentsOf: url) == Data([0xEF, 0xBB, 0xBF]) + Data(renewed.text.utf8))
        }
    }

    private func waitingTabs(
        _ url: URL, barrier: SavePublicationBarrier, fails: Bool
    ) async throws -> (WorkspaceModel, FileDocument) {
        let directory = url.deletingLastPathComponent()
        let writer = FileStore(afterBaselineVerification: { _ in
            barrier.arriveAndWait()
            if fails {
                throw CocoaError(.fileWriteNoPermission)
            }
        })
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let first = try await FileDocument.create(fileURL: url, fileStore: writer, recoveryBuffer: buffer).load()
        let peer = first.edited(text: "other tab")
        try #require(await peer.persistRecovery())
        let tab = try await first.withReplacementRecoveryLifetime(buffer.mintRecoveryEpoch())
        let model = try await retainedTab(tab, directory: directory)
        model.setSaveAsSessionPublisher { true }
        try #require(model.activeDocument?.recoveryEpoch == tab.recoveryEpoch)
        return (model, peer)
    }

    @Test func savingNewTextKeepsThePendingCloseNoticeUntilRetrySucceeds() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("Source.md")
        try Data("before".utf8).write(to: url)
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let document = try await FileDocument.create(fileURL: url, recoveryBuffer: buffer).load()
        let model = try await retainedTab(document, directory: directory)
        model.setSaveAsSessionPublisher { true }
        model.tabStore.updateActiveDocument { $0.edited(text: "after") }
        await model.save()
        #expect(try Data(contentsOf: url) == Data("after".utf8))
        #expect(model.activeDocument?.state == .clean && model.hasPendingRecoveryCleanup)
        if case .recoveryCleanupRequired = model.lastError {} else {
            Issue.record("Save hid the close retry")
        }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup && model.lastError == nil)
    }
}
