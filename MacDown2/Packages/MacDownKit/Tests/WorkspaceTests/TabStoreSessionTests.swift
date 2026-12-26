import FileCore
import Foundation
import Testing
@testable import Workspace

@MainActor
@Suite("TabStoreSession")
struct TabStoreSessionTests {
    private func restartWithRefusedSessions(_ attempts: Int, at root: URL,
                                            session: WorkspaceSessionStore) async throws -> String {
        var writer = session
        writer.beforePublication = { _ in throw CocoaError(.fileWriteNoPermission) }
        let original = try #require(session.loadSession())
        var expected = "moved draft"
        var previousID: String?
        var copies: [String]?
        for attempt in 0 ..< attempts {
            let store = TabStore(sessionStore: writer, recoveryBuffer: RecoveryBuffer(recoveryDirectory: root))
            await store.restoreSessionIfNeeded()
            let draft = try #require(store.activeDocument)
            #expect(draft.text.isExactlyEqual(to: expected))
            #expect(draft.fileURL == nil)
            if let previousID {
                #expect(previousID == draft.id)
            }
            previousID = draft.id
            expected += "\r\nedit \(attempt) e\u{301}"
            store.updateActiveDocument { $0.edited(text: expected) }
            try #require(await !store.saveSession(verifyingPublication: true))
            try #require(session.loadSession() == original)
            let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
                .filter { $0.hasSuffix(".recovery.md") }.sorted()
            if let copies {
                #expect(files == copies)
            }
            copies = files
        }
        return expected
    }

    @Test(arguments: [0, 2])
    func anotherOwnerAtTheOldPathDoesNotStrandARestoredDraft(refusals: Int) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let root = directory.appendingPathComponent("Recovery")
        let before = directory.appendingPathComponent("before.md")
        let after = directory.appendingPathComponent("after.md")
        try Data("old".utf8).write(to: before)
        let buffer = RecoveryBuffer(recoveryDirectory: root)
        let session = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        // The window's delayed autosave must not write to the coordinator's
        // canonical session behind the refusing rename publisher.
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
        let first = try await FileDocument.create(fileURL: before, recoveryBuffer: buffer).load()
        store.newTab(document: first)
        try #require(session.saveSessionVerified(store.currentSession()))
        store.setRenameSessionPublisher { false }
        try FileManager.default.moveItem(at: before, to: after)
        try #require(await !store.documentWasRenamed(from: before, to: after))
        let moved = try #require(store.activeDocument)
        try #require(moved.fileURL == after.standardizedFileURL)
        try Data("another file".utf8).write(to: before)
        let other = try await FileDocument.create(fileURL: before, recoveryBuffer: buffer).load()
            .edited(text: "other draft")
        try #require(await other.persistRecovery())
        try #require(await moved.edited(text: "moved draft").persistRecovery())
        try #require(session.loadSession()?.tabs.first?.fileURL == before.standardizedFileURL)

        let expected = try await restartWithRefusedSessions(refusals, at: root, session: session)
        let fresh = TabStore(sessionStore: session, recoveryBuffer: RecoveryBuffer(recoveryDirectory: root))
        await fresh.restoreSessionIfNeeded()
        try #require(fresh.activeDocument?.text.isExactlyEqual(to: expected) == true)
        #expect(fresh.activeDocument?.fileURL == nil)
        #expect(fresh.activeDocument?.state != .clean)
        #expect(fresh.activeDocument?.id != other.id)
        #expect(fresh.activeDocument?.id != moved.id)
        let later = "later edit\r\ne\u{301}"
        fresh.updateActiveDocument { $0.edited(text: later) }
        #expect(await fresh.saveSession(verifyingPublication: true))
        let reader = RecoveryBuffer(recoveryDirectory: root)
        let again = TabStore(sessionStore: session, recoveryBuffer: reader)
        await again.restoreSessionIfNeeded()
        #expect(again.activeDocument?.text.isExactlyEqual(to: later) == true)
        #expect(again.activeDocument?.fileURL == nil)
        #expect(again.activeDocument?.id == fresh.activeDocument?.id)
        #expect(try await reader.load(for: other.id, epoch: other.recoveryEpoch) == "other draft")
        #expect(try Data(contentsOf: before) == Data("another file".utf8))
        #expect(try Data(contentsOf: after) == Data("old".utf8))
    }

    @Test func sessionRoundTripRestoresTabsOrderAndActiveTab() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let fileURL = directory.appendingPathComponent("saved.md")
        _ = try? FileStore().write("file", to: fileURL)

        let sessionStore = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let recoveryBuffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let store = TabStore(sessionStore: sessionStore, recoveryBuffer: recoveryBuffer)
        store.newTab()
        store.updateActiveDocument { $0.updatingText("untitled") }
        let untitledID = store.tabs[0].id
        _ = await store.openFileInTab(fileURL)
        guard let fileTabID = store.activeTabID else {
            Issue.record("Expected file tab to be active")
            return
        }
        store.togglePin(fileTabID)
        store.activate(untitledID)

        await store.saveSession()

        let restored = TabStore(sessionStore: sessionStore, recoveryBuffer: recoveryBuffer)
        await restored.restoreSessionIfNeeded()

        #expect(restored.tabs.count == 2)
        #expect(restored.tabs[0].id == fileTabID)
        #expect(restored.tabs[0].document.fileURL == fileURL)
        #expect(restored.tabs[0].document.text == "file")
        #expect(restored.tabs[0].document.state == .clean)
        #expect(restored.tabs[0].isPinned)
        #expect(restored.tabs[1].id == untitledID)
        #expect(restored.tabs[1].document.fileURL == nil)
        #expect(restored.tabs[1].document.text == "untitled")
        #expect(restored.tabs[1].document.state == .dirty)
        #expect(restored.activeTabID == untitledID)
    }

    @Test func restoreDropsMissingFileTab() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let fileURL = directory.appendingPathComponent("gone.md")
        let sessionStore = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let recoveryBuffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let store = TabStore(sessionStore: sessionStore, recoveryBuffer: recoveryBuffer)
        store.newTab()
        let untitledID = store.tabs[0].id
        store.updateActiveDocument { $0.updatingText("untitled") }
        await store.saveSession()

        guard var session = sessionStore.loadSession() else {
            Issue.record("Expected session to be saved")
            return
        }
        session.tabs.append(TabRecord(id: UUID(), fileURL: fileURL, isPinned: false))
        sessionStore.saveSession(session)

        let restored = TabStore(sessionStore: sessionStore, recoveryBuffer: recoveryBuffer)
        await restored.restoreSessionIfNeeded()

        #expect(restored.tabs.count == 1)
        #expect(restored.tabs.first?.id == untitledID)
    }

    @Test func restoreKeepsMissingDirtyFileWhenRecoveryExists() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let fileURL = directory.appendingPathComponent("gone.md")
        let sessionStore = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let recoveryBuffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let record = TabRecord(id: UUID(), fileURL: fileURL)
        sessionStore.saveSession(WorkspaceSession(tabs: [record], activeTabID: record.id))
        try? await recoveryBuffer.save(content: "keep me", for: fileURL.absoluteString)

        let restored = TabStore(sessionStore: sessionStore, recoveryBuffer: recoveryBuffer)
        await restored.restoreSessionIfNeeded()

        #expect(restored.tabs.count == 1)
        #expect(restored.tabs[0].document.text == "keep me")
        #expect(restored.tabs[0].document.state == .dirty)
        #expect(restored.tabs[0].document.fileURL == fileURL)
    }

    @Test func restoreDropsUntitledWithoutRecovery() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let sessionStore = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        sessionStore.saveSession(WorkspaceSession(
            tabs: [TabRecord(id: UUID(), untitledDocumentID: "no-such-buffer", isPinned: false)],
            activeTabID: nil
        ))

        let store = TabStore(
            sessionStore: sessionStore,
            recoveryBuffer: RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        )
        await store.restoreSessionIfNeeded()

        #expect(store.tabs.isEmpty)
    }

    @Test func restoreCorruptSessionIsEmpty() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("session.json")
        try? "not json".write(to: url, atomically: true, encoding: .utf8)

        let store = TabStore(
            sessionStore: WorkspaceSessionStore(fileURL: url),
            recoveryBuffer: RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        )
        await store.restoreSessionIfNeeded()

        #expect(store.tabs.isEmpty)
    }

    @Test func saveSessionAutosavesDirtyFileTab() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let fileURL = directory.appendingPathComponent("doc.md")
        _ = try? FileStore().write("disk", to: fileURL)

        let sessionStore = WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json"))
        let recoveryBuffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let store = TabStore(sessionStore: sessionStore, recoveryBuffer: recoveryBuffer)
        _ = await store.openFileInTab(fileURL)
        store.updateActiveDocument { $0.updatingText("dirty") }

        await store.saveSession()

        let recovered = try? await recoveryBuffer.load(for: store.tabs[0].document.id)
        #expect(recovered == "dirty")
    }

    @Test func saveSessionAutosavesUntitledDirtyTab() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let recoveryBuffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recoveryBuffer)
        store.newTab()
        store.updateActiveDocument { $0.updatingText("untitled dirty") }

        await store.saveSession()

        let recovered = try? await recoveryBuffer.load(for: store.tabs[0].document.id)
        #expect(recovered == "untitled dirty")
    }

    @Test func sessionRoundTripRestoresPreviewLayout() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let recoveryBuffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let sessionStore = FakeSessionStore()
        let store = TabStore(sessionStore: sessionStore, recoveryBuffer: recoveryBuffer)
        store.newTab()
        store.updateActiveDocument { $0.updatingText("untitled") }
        let id = store.tabs[0].id
        store.setPreviewLayout(.split(fraction: 0.7), for: id)

        await store.saveSession()

        let restored = TabStore(sessionStore: sessionStore, recoveryBuffer: recoveryBuffer)
        await restored.restoreSessionIfNeeded()

        #expect(restored.tabs.count == 1)
        #expect(restored.tabs[0].previewLayout == .split(fraction: 0.7))
    }

    @Test func previewLayoutIsClampedWhenStored() {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let store = TabStore(
            sessionStore: FakeSessionStore(),
            recoveryBuffer: RecoveryBuffer(recoveryDirectory: directory)
        )
        store.newTab()
        let id = store.tabs[0].id
        store.setPreviewLayout(.split(fraction: 0.95), for: id)

        #expect(store.tabs[0].previewLayout == .split(fraction: 0.85))
    }
}
