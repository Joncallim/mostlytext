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
        for attempt in 0...1 {
            if attempt == 1 { await model.retryRecoveryCleanup() }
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

    private func requireFailedSave(_ model: WorkspaceModel) throws {
        guard case .saveFailed = model.lastError else {
            throw Failure.missingNotice
        }
    }

    private enum Failure: Error {
        case missingNotice
    }

    // Reproduce the existing button in WorkspaceRecoveryRequiredNotice.
    private func pressRetry(_ model: WorkspaceModel) async {
        guard case .saveFailed = model.lastError else { return }
        await model.save()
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
