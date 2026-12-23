import FileCore
import Foundation
import Testing
@testable import Workspace

@MainActor
@Suite("TabStoreSession")
struct TabStoreSessionTests {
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

        let store = TabStore(sessionStore: sessionStore)
        await store.restoreSessionIfNeeded()

        #expect(store.tabs.isEmpty)
    }

    @Test func restoreCorruptSessionIsEmpty() async {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("session.json")
        try? "not json".write(to: url, atomically: true, encoding: .utf8)

        let store = TabStore(sessionStore: WorkspaceSessionStore(fileURL: url))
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

    @Test func changedCleanFileDropsHiddenReadingPositionButKeepsTheFallback() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let url = directory.appendingPathComponent("sections.md")
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        try Data("ab\r\ncd".utf8).write(to: url)
        let document = try FileDocument(fileURL: url, recoveryBuffer: recovery).load()
        let record = TabRecord(
            id: UUID(), fileURL: url, documentRecoveryEpoch: document.recoveryEpoch,
            cursorPosition: 1, selectionLength: 1, scrollOffset: 30, previewSourceOffset: 4,
            previewLayout: .previewOnly, baseSHA256: document.baselineSHA256
        )
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        let same = try #require(await store.restoreTab(from: record))
        #expect(same.previewSourceOffset == 4)
        try Data("ef\r\ngh".utf8).write(to: url, options: .atomic)
        let changed = try #require(await store.restoreTab(from: record))
        #expect(changed.document.text == "ef\r\ngh")
        #expect(changed.previewSourceOffset == nil)
        #expect(changed.cursorPosition == 1)
        #expect(changed.selectionLength == 1)
        #expect(changed.scrollOffset == 30)
    }

    @Test func interruptedNewerDraftNeverInheritsAnOlderParagraph() async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let epoch = UUID()
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let record = TabRecord(
            id: UUID(), untitledDocumentID: "draft", documentRecoveryEpoch: epoch,
            cursorPosition: 1, scrollOffset: 30, previewSourceOffset: 4, previewLayout: .previewOnly
        )
        let store = TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: recovery)
        try await recovery.save(content: "ab\r\ncd", for: "draft", version: 1, epoch: epoch)
        #expect(try await store.restoreTab(from: record)?.previewSourceOffset == 4)
        try await recovery.save(content: "ef\r\ngh", for: "draft", version: 2, epoch: epoch)
        let changed = try #require(await store.restoreTab(from: record))
        #expect(changed.document.text == "ef\r\ngh")
        #expect(changed.previewSourceOffset == nil)
        #expect(changed.scrollOffset == 30)
    }

    @Test func previewLayoutIsClampedWhenStored() {
        let store = TabStore(sessionStore: FakeSessionStore())
        store.newTab()
        let id = store.tabs[0].id
        store.setPreviewLayout(.split(fraction: 0.95), for: id)

        #expect(store.tabs[0].previewLayout == .split(fraction: 0.85))
    }
}
