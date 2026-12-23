@testable import FileCore
import Foundation
import Testing
@testable import Workspace

/// `isCreatingDocument` is what `ContentAreaView`'s empty state reads to
/// distinguish "no document, press ⌘N" from "the ⌘N you just pressed hasn't
/// landed yet" — `WindowCoordinator.newDocument(addAsTab:)` shows the window
/// before `newManagedDocument` resolves. The one real risk is the flag
/// getting stuck `true` on a failure exit; both paths are covered here.
@MainActor
@Suite("WorkspaceModel isCreatingDocument")
struct WorkspaceModelCreatingDocumentTests {
    @Test func isCreatingDocumentClearsAfterASuccessfulCreate() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())

        #expect(!model.isCreatingDocument)
        let published = await model.newManagedDocument()

        #expect(published)
        #expect(!model.isCreatingDocument)
    }

    @Test func isCreatingDocumentClearsWhenPublicationIsDeclined() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())

        let published = await model.newManagedDocument(shouldPublish: { false })

        #expect(!published)
        #expect(!model.isCreatingDocument)
        #expect(model.activeDocument == nil)
    }
}

extension WorkspaceModelCreatingDocumentTests {
    @Test func presentingAWindowCannotBypassTheRecoveryLedger() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let root = directory.appendingPathComponent("Recovery", isDirectory: true)
        let ledger = root.appendingPathComponent("recovery-fences.json", isDirectory: true)
        try FileManager.default.createDirectory(at: ledger, withIntermediateDirectories: true)
        let recovery = RecoveryBuffer(recoveryDirectory: root)
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        let model = WorkspaceModel(tabStore: store, stateStore: FakeStateStore())
        var presentations = 0
        let present: @MainActor () -> Void = {
            #expect(model.isCreatingDocument)
            #expect(model.activeDocument == nil)
            presentations += 1
        }

        let blocked = await model.newManagedDocument(presentWindow: present)
        #expect(!blocked && !model.isCreatingDocument)
        #expect(model.activeDocument == nil)
        guard case .recoveryCleanupRequired = model.lastError else {
            Issue.record("An unreadable recovery ledger cannot admit a document")
            return
        }
        try FileManager.default.removeItem(at: ledger)
        let declined = await model.newManagedDocument(presentWindow: present, shouldPublish: { false })
        #expect(!declined && !model.isCreatingDocument)
        #expect(model.activeDocument == nil)

        let accepted = await model.newManagedDocument(presentWindow: present)
        #expect(accepted && !model.isCreatingDocument)
        #expect(model.activeDocument?.text == "")
        #expect(model.lastError == nil)
        #expect(presentations == 3)
    }
}
