@testable import FileCore
import Foundation
import Testing
@testable import Workspace

@MainActor
@Suite("WorkspaceModel save retry progress")
struct WorkspaceModelSaveRetryIndicatorTests {
    @Test func aMetadataConflictRetryKeepsOneLogicalSaveOperation() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("doc.md")
        _ = try FileStore().write("baseline", to: url)
        let barrier = SavePublicationBarrier()
        barrier.holdSecondPublication()
        defer { barrier.cancelAndAllowPublication() }
        let heldStore = FileStore(afterBaselineVerification: { _ in
            if barrier.hasArrived {
                barrier.secondSaveEnteredWriterLane()
            } else {
                barrier.arriveAndWait()
            }
        })
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let document = try FileDocument(fileURL: url, fileStore: heldStore, recoveryBuffer: recovery)
            .load().edited(text: "local edit")
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        store.newTab(document: document)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())

        let save = Task { await model.save() }
        guard await firstPublicationArrived(barrier) else {
            await save.value
            Issue.record("The first save did not reach publication")
            return
        }
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: 3600)],
            ofItemAtPath: url.path
        )
        barrier.allowPublication()
        guard await retryEnteredWriterLane(barrier) else {
            await save.value
            Issue.record("The metadata conflict did not reach its retry")
            return
        }

        #expect(model.isSavingActiveDocument)
        #expect(model.activeSaveOperations.count == 1, "the retry is one logical user save")
        barrier.allowSecondPublication()
        await save.value
        #expect(model.activeSaveOperations.isEmpty)
        #expect(!model.isSavingActiveDocument)
        #expect(try FileStore().read(from: url).content == "local edit")
    }

    @Test func aRetryRequiringADestinationStopsSaveProgressBeforeReportingThePicker() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let document = FileDocument(recoveryBuffer: recovery).updatingText("local edit")
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        store.newTab(document: document)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        let operation = model.beginSavingIndicator(for: document)

        let result = await model.saveAttempt(
            isRetry: true,
            destinationPolicy: .reportRequirement,
            encodingOverride: nil,
            target: document,
            continuingOperation: operation
        )

        #expect(result == .requiresDestination)
        #expect(!model.isSavingActiveDocument)
        #expect(model.activeSaveOperations.isEmpty)
    }

    private func firstPublicationArrived(_ barrier: SavePublicationBarrier) async -> Bool {
        await waitForSignal(
            timeout: .seconds(30),
            wait: { await barrier.waitForFirstPublication() },
            onTimeout: { barrier.cancelWaiters() }
        )
    }

    private func retryEnteredWriterLane(_ barrier: SavePublicationBarrier) async -> Bool {
        await waitForSignal(
            timeout: .seconds(30),
            wait: { await barrier.waitForSecondSaveToEnterWriterLane() },
            onTimeout: { barrier.cancelWaiters() }
        )
    }
}

extension WorkspaceModelSaveRetryIndicatorTests {
    @Test(arguments: [false, true], ["baseline", "draft"])
    func aSubstitutedPublicationCannotRebindOrRetry(saveAs: Bool, external: String) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("original.md")
        let dest = saveAs ? directory.appendingPathComponent("existing.md") : url
        let displaced = directory.appendingPathComponent("ours.md")
        let witness = directory.appendingPathComponent("external.md")
        let files = FileStore()
        _ = try files.write("baseline", to: url)
        if saveAs {
            _ = try files.write("baseline", to: dest)
        }
        let writer = FileStore(afterReplacement: { url in
            try FileManager.default.moveItem(at: url, to: displaced)
            try Data(external.utf8).write(to: url)
            try FileManager.default.linkItem(at: url, to: witness)
        })
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let document = try FileDocument(fileURL: url, fileStore: writer, recoveryBuffer: recovery)
            .load().edited(text: "draft")
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        store.newTab(document: document)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        var rewrites = 0
        model.onDocumentWritten = { _ in rewrites += 1 }
        if saveAs {
            await model.saveAs(to: dest, expecting: document)
        } else {
            await model.save()
        }
        #expect(rewrites == 0)
        #expect(model.lastError != nil)
        #expect(model.activeDocument?.state == .dirty)
        #expect(model.activeDocument?.fileURL == document.fileURL)
        #expect(model.activeDocument?.lastKnownRevision == document.lastKnownRevision)
        #expect(model.activeDocument?.text == "draft")
        #expect(try Data(contentsOf: displaced) == Data("draft".utf8))
        #expect(try Data(contentsOf: dest) == Data(external.utf8))
        let other = try files.readRevision(from: dest)
        #expect(try files.readRevision(from: witness).fileObjectID == other.fileObjectID)
    }
}

extension WorkspaceModelSaveRetryIndicatorTests {
    @Test func restoringTheBaselineInPlaceAfterPublicationDoesNotInviteAnotherSave() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("source.md")
        let witness = directory.appendingPathComponent("witness.md")
        let files = FileStore()
        _ = try files.write("baseline", to: url)
        let writer = FileStore(afterReplacement: { url in
            try FileManager.default.linkItem(at: url, to: witness)
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: Data("baseline".utf8))
        })
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let document = try FileDocument(fileURL: url, fileStore: writer, recoveryBuffer: recovery)
            .load().edited(text: "draft")
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        store.newTab(document: document)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        await model.save()
        #expect(model.lastError != nil)
        #expect(model.activeDocument?.state == .dirty)
        #expect(model.activeDocument?.text == "draft")
        #expect(model.activeDocument?.lastKnownRevision == document.lastKnownRevision)
        #expect(try Data(contentsOf: url) == Data("baseline".utf8))
        #expect(try files.readRevision(from: url).fileObjectID == files.readRevision(from: witness).fileObjectID)
    }
}
