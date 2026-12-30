@testable import FileCore
import Foundation
import Synchronization
import Testing
@testable import Workspace

@MainActor
struct SaveFailureRetryTests {
    @Test(arguments: [true, false])
    func retrySaveAsNeverWritesThroughToTheOriginal(destinationChanged: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let first = directory.appendingPathComponent("source.md")
        let requested = directory.appendingPathComponent("copy.md")
        let fresh = directory.appendingPathComponent("fresh.md")
        let failures = RetryFailures(count: destinationChanged ? 0 : 1)
        let panel = FakeFilePanelProvider()
        let model = try loaded(first, panel: panel, failures: failures)
        let document = try #require(model.activeDocument)
        let choice = SaveAsDestination.capture(requested)
        _ = try choice.get()
        if destinationChanged {
            try Data("outside".utf8).write(to: requested)
        }

        await model.saveAs(to: choice, expecting: document)
        try requireFailedSave(model)
        #expect(try Data(contentsOf: first) == Data("original".utf8))
        #expect(model.activeDocument?.state == .dirty)
        model.tabStore.updateActiveDocument { $0.edited(text: "newer\r\ncafé") }
        // A fresh panel is allowed to return Cancel.
        await pressRetry(model)
        #expect(try Data(contentsOf: first) == Data("original".utf8))
        #expect(model.activeDocument?.state == .dirty)
        #expect(model.activeDocument?.fileURL == first)
        if destinationChanged {
            #expect(try Data(contentsOf: requested) == Data("outside".utf8))
        } else {
            #expect(!FileManager.default.fileExists(atPath: requested.path))
        }
        panel.nextSaveURL = fresh
        await pressRetry(model)
        #expect(try Data(contentsOf: first) == Data("original".utf8))
        #expect(model.activeDocument?.fileURL == fresh)
        #expect(model.activeDocument?.state == .clean)
        #expect(try Data(contentsOf: fresh) == Data("newer\r\ncafé".utf8))
        #expect(model.lastError == nil)
    }

    @Test(arguments: [true, false])
    func retryRespectsTheEncodingChoice(explicit: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("source.md")
        let model = try loaded(file, panel: FakeFilePanelProvider(), failures: RetryFailures(count: 1))
        let encoding = FileEncodingMetadata(encoding: .utf16LittleEndian, bom: .utf16LittleEndian)
        if explicit {
            _ = await model.saveWithoutDestinationPrompt(encoding: encoding)
        } else {
            await model.save()
        }
        try requireFailedSave(model)
        #expect(try Data(contentsOf: file) == Data("original".utf8))
        #expect(model.activeDocument?.encoding == .utf8Default)
        await pressRetry(model)
        let expected = explicit ? Data([255, 254, 99, 0, 111, 0, 112, 0, 121, 0]) : Data("copy".utf8)
        #expect(try Data(contentsOf: file) == expected)
        #expect(model.activeDocument?.encoding == (explicit ? encoding : .utf8Default))
        #expect(model.activeDocument?.state == .clean)
        #expect(model.lastError == nil)
    }

    @Test func repeatedFailureRevealsTheActualRecoveryRecord() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("source notes.md")
        let failures = RetryFailures(count: 2)
        let recovery = RecoveryBuffer(
            recoveryDirectory: directory.appendingPathComponent("Recovery"),
            hooks: RecoveryBufferHooks(beforeRecoveryRemoval: { _ in try failures.check() })
        )
        let model = try loaded(file, panel: FakeFilePanelProvider(), recovery: recovery)
        let document = try #require(model.activeDocument)
        #expect(await document.persistRecovery())
        let location = await recovery.recoveryLocation(for: document.id, epoch: document.recoveryEpoch)
        await model.save()
        for attempt in 0 ... 1 {
            if attempt == 1 {
                await model.retryRecoveryCleanup()
            }
            #expect(model.hasPendingRecoveryCleanup)
            guard case let .recoveryCleanupRequired(url) = model.lastError else {
                Issue.record("Missing recovery error")
                return
            }
            #expect(url == location)
            #expect(FileManager.default.fileExists(atPath: location.path))
        }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(model.lastError == nil)
        #expect(try Data(contentsOf: file) == Data("copy".utf8))
    }

    @Test func aDismissedOrSupersededFailureCannotRetry() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("source.md")
        let model = try loaded(file, panel: FakeFilePanelProvider(), failures: RetryFailures(count: 2))
        await model.save()
        guard case let .saveFailed(_, first) = model.lastError else { throw Failure.missingNotice }
        await model.save()
        guard case let .saveFailed(_, second) = model.lastError else { throw Failure.missingNotice }
        #expect(model.canRetrySave(second))
        await rejectRetry(first, model: model)
        #expect(model.canRetrySave(second))
        model.dismissLastError()
        await rejectRetry(second, model: model)
        #expect(try Data(contentsOf: file) == Data("original".utf8))
    }

    @Test(arguments: [true, false])
    func retryCannotFollowAReopenedDocumentOrTabSwitch(reopen: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("source.md")
        let model = try loaded(file, panel: FakeFilePanelProvider(), failures: RetryFailures(count: 1))
        await model.save()
        guard case let .saveFailed(_, retry) = model.lastError else { throw Failure.missingNotice }
        let first = try #require(model.tabStore.activeTabID)
        if reopen {
            let other = try FileDocument(fileURL: file, recoveryBuffer: model.tabStore.recoveryBuffer)
                .load().edited(text: "different lifetime")
            model.tabStore.updateActiveDocument { _ in other }
        } else {
            model.tabStore.newTab(document: FileDocument(recoveryBuffer: model.tabStore.recoveryBuffer))
            await rejectRetry(retry, model: model)
            model.tabStore.activate(first)
        }
        await rejectRetry(retry, model: model)
        #expect(try Data(contentsOf: file) == Data("original".utf8))
    }

    @Test func laterUnrepresentableEditsAreStillProtectedOnRetry() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("source.md")
        let model = try loaded(file, panel: FakeFilePanelProvider(), failures: RetryFailures(count: 1))
        let encoding = FileEncodingMetadata(encoding: .isoLatin1, bom: .none)
        _ = await model.saveWithoutDestinationPrompt(encoding: encoding)
        try requireFailedSave(model)
        model.tabStore.updateActiveDocument { $0.edited(text: "copy ☕️") }
        await pressRetry(model)
        guard case let .textNotRepresentable(name) = model.lastError else { throw Failure.missingNotice }
        #expect(name == encoding.displayName)
        #expect(try Data(contentsOf: file) == Data("original".utf8))
        #expect(model.activeDocument?.encoding == .utf8Default)
        #expect(model.activeDocument?.text == "copy ☕️")
        #expect(model.activeDocument?.state == .dirty)
    }

    @Test func failedSessionRetryCannotHideANewerMessage() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("source.md")
        let model = try loaded(file, panel: FakeFilePanelProvider())
        let document = try #require(model.activeDocument)
        model.pendingRecoveryCleanupActions.insert(.publishSession(for: document))
        model.saveAsSessionPublisher = { [weak model] in
            model?.lastError = .unresolvedExternalConflict
            return false
        }
        await model.retryRecoveryCleanup()
        #expect(model.hasPendingRecoveryCleanup)
        guard case .unresolvedExternalConflict = model.lastError else { throw Failure.missingNotice }
        model.saveAsSessionPublisher = { false }
        await model.retryRecoveryCleanup()
        guard case .recoveryCleanupRequired(nil) = model.lastError else { throw Failure.missingNotice }
        model.saveAsSessionPublisher = { true }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(model.lastError == nil)
    }

    @Test(arguments: [true, false])
    func retryAfterBackingLossNeverRecreatesTheOriginal(explicit: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("source.md")
        let model = try loaded(file, panel: FakeFilePanelProvider(), failures: RetryFailures(count: 1))
        if explicit {
            _ = await model.saveWithoutDestinationPrompt(
                encoding: FileEncodingMetadata(encoding: .utf16LittleEndian, bom: .utf16LittleEndian)
            )
        } else {
            await model.save()
        }
        guard case let .saveFailed(_, retry) = model.lastError else { throw Failure.missingNotice }
        try FileManager.default.removeItem(at: file)
        model.tabStore.updateActiveDocument { $0.markingBackingUnavailable(.missingOrMoved) }
        #expect(model.canRetrySave(retry) == !explicit)
        var requests = 0
        await model.retrySave(retry) { requests += 1 }
        #expect(requests == (explicit ? 0 : 1))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(model.activeDocument?.state == .dirty)
        #expect(model.activeDocument?.text == "copy")
        #expect(model.activeDocument?.encoding == .utf8Default)
    }

    @Test func conflictDisablesInPlaceRetryWithoutSuppressingTheNewerDecision() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("source.md")
        let model = try loaded(file, panel: FakeFilePanelProvider(), failures: RetryFailures(count: 1))
        await model.save()
        guard case let .saveFailed(_, retry) = model.lastError else { throw Failure.missingNotice }
        try Data("external".utf8).write(to: file)
        let revision = try FileStore().readSnapshot(from: file).revision
        model.tabStore.updateActiveDocument { $0.markingExternalConflict(with: revision) }
        await rejectRetry(retry, model: model)
        #expect(model.activeDocument?.state == .conflict)
        #expect(try Data(contentsOf: file) == Data("external".utf8))
        #expect(model.activeDocument?.text == "copy")
    }
}

extension SaveFailureRetryTests {
    @Test func internalMetadataIsNeverOfferedAsADraftInFinder() {
        let model = WorkspaceModel(stateStore: FakeStateStore())
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let path = directory.appendingPathComponent("internal.retired")
        let errors: [RecoveryBufferError] = [
            .markerWriteFailed(path, 5), .writeFailed(path, 5),
            .verificationFailed(path), .removalFailed(path, 5),
        ]
        for error in errors {
            guard case .recoveryCleanupRequired(nil) = model.recoveryCleanupError(.failed(error)) else {
                Issue.record("Unexpected recovery payload for \(error)")
                continue
            }
        }
    }

    private func rejectRetry(_ retry: SaveFailureRetry, model: WorkspaceModel) async {
        #expect(!model.canRetrySave(retry))
        await model.retrySave(retry) { Issue.record("An expired action requested a panel") }
    }

    private func requireFailedSave(_ model: WorkspaceModel) throws {
        guard case .saveFailed = model.lastError else {
            throw Failure.missingNotice
        }
    }

    private enum Failure: Error {
        case missingNotice
    }

    private func pressRetry(_ model: WorkspaceModel) async {
        guard case let .saveFailed(_, retry) = model.lastError else {
            Issue.record("Retry should still be available")
            return
        }
        await model.retrySave(retry) { await model.saveAs() }
    }

    private func loaded(
        _ url: URL, panel: FakeFilePanelProvider, failures: RetryFailures? = nil, recovery: RecoveryBuffer? = nil
    ) throws -> WorkspaceModel {
        try Data("original".utf8).write(to: url)
        let buffer = recovery ?? RecoveryBuffer(recoveryDirectory: url.deletingLastPathComponent()
            .appendingPathComponent("Recovery"))
        let writer = FileStore(afterBaselineVerification: { _ in try failures?.check() })
        let document = try FileDocument(fileURL: url, fileStore: writer, recoveryBuffer: buffer)
            .load().edited(text: "copy")
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        store.newTab(document: document)
        return WorkspaceModel(tabStore: store, stateStore: FakeStateStore(), panel: panel)
    }
}

extension SaveFailureRetryTests {
    @Test(arguments: [false, true])
    func undoToInFlightSnapshotRetiresRecoveryWithoutRollingBackItsVersion(retry: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("return.md")
        _ = try FileStore().write("before", to: url)
        let failures = RetryFailures(count: retry ? 1 : 0)
        let recovery = RecoveryBuffer(
            recoveryDirectory: directory.appendingPathComponent("Recovery"),
            hooks: RecoveryBufferHooks(beforeRecoveryRemoval: { _ in try failures.check() })
        )
        let barrier = SavePublicationBarrier()
        defer { barrier.cancelAndAllowPublication() }
        let writer = FileStore(afterBaselineVerification: { _ in barrier.arriveAndWait() })
        let document = try FileDocument(fileURL: url, fileStore: writer, recoveryBuffer: recovery)
            .load().edited(text: "submitted")
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        // Drive the delayed recovery write at the exact point under test.
        store.saveTask = Task {}
        store.newTab(document: document)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        try #require(await document.persistRecovery())
        let save = Task { await model.save() }
        try #require(await waitForSignal(
            timeout: .seconds(30), wait: { await barrier.waitForFirstPublication() },
            onTimeout: { barrier.cancelWaiters() }
        ))
        // The editor keeps both edits dirty while the Save is in flight.
        store.updateActiveDocument { $0.edited(text: "typing") }
        let late = try #require(model.activeDocument)
        store.updateActiveDocument { $0.edited(text: "submitted") }
        let returned = try #require(model.activeDocument)
        if !retry {
            try #require(await returned.persistRecovery())
        }
        barrier.allowPublication()
        await save.value
        try #require(!barrier.publicationTimedOut)

        if retry {
            try #require(model.hasPendingRecoveryCleanup)
            await model.retryRecoveryCleanup()
        }
        try #require(!model.hasPendingRecoveryCleanup)
        let saved = try #require(model.activeDocument)
        #expect(try Data(contentsOf: url) == Data("submitted".utf8))
        #expect(saved.state == .clean)
        #expect(saved.mutationGeneration > returned.mutationGeneration)
        #expect(await !late.persistRecovery())
        #expect(try await recovery.load(for: saved.id, epoch: saved.recoveryEpoch) == nil)
        store.updateActiveDocument { $0.edited(text: "next revision") }
        let next = try #require(model.activeDocument)
        #expect(await next.persistRecovery())
        #expect(try await recovery.load(for: next.id, epoch: next.recoveryEpoch) == "next revision")
    }
}

private final class RetryFailures: Sendable {
    private let remaining: Mutex<Int>

    init(count: Int) {
        remaining = Mutex(count)
    }

    func check() throws {
        try remaining.withLock { count in
            if count > 0 {
                count -= 1
                throw POSIXError(.EACCES)
            }
        }
    }
}
