import FileCore
import Foundation
import Testing
@testable import Workspace

@MainActor
struct TabStoreDocumentFilePublicationTests {
    private let storage = WorkspaceTestStorage()

    @Test func inactiveInsertionNotifiesBeforePublicationWhileTextEditsDoNot() {
        let store = storage.makeTabStore()
        store.newTab(document: FileDocument(text: "first", recoveryBuffer: storage.buffer))
        let active = store.activeTabID
        let later = URL(fileURLWithPath: "/tmp/later.md")
        let incoming = WorkspaceTab(document: FileDocument(fileURL: later, recoveryBuffer: storage.buffer))
        var calls = 0
        defer { store.setDocumentFilesWillPublish(nil) }
        store.setDocumentFilesWillPublish { newTabs in
            calls += 1
            #expect(store.tabs.count == 1)
            #expect(newTabs.count == 2)
            #expect(newTabs.last?.id == incoming.id)
            #expect(store.activeTabID == active)
        }
        store.updateActiveDocument { $0.updatingText("edited") }
        #expect(calls == 0)
        store.tabs.append(incoming)
        #expect(calls == 1)
        #expect(store.activeTabID == active)
    }

    @Test func changedURLNotifiesBeforeTheOldNameDisappears() {
        let store = storage.makeTabStore()
        let old = URL(fileURLWithPath: "/tmp/original.md")
        let new = URL(fileURLWithPath: "/tmp/replaced.md")
        store.newTab(document: FileDocument(fileURL: old, recoveryBuffer: storage.buffer))
        var calls = 0
        defer { store.setDocumentFilesWillPublish(nil) }
        store.setDocumentFilesWillPublish { incoming in
            calls += 1
            #expect(store.activeDocument?.fileURL == old)
            #expect(incoming.first?.document.fileURL == new)
        }
        store.updateActiveDocument { _ in FileDocument(fileURL: new, recoveryBuffer: storage.buffer) }
        #expect(calls == 1)
    }

    @Test func aChangedPhysicalObjectAtTheSameURLNotifiesBeforePublication() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tab-backing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("source.md")
        try Data("original".utf8).write(to: url)
        let original = try FileDocument(fileURL: url, recoveryBuffer: storage.buffer).load()
        let store = storage.makeTabStore()
        store.newTab(document: original)
        try Data("replacement".utf8).write(to: url, options: .atomic)
        let replacement = try FileDocument(fileURL: url, recoveryBuffer: storage.buffer).load()
        #expect(original.lastKnownRevision?.fileObjectID != replacement.lastKnownRevision?.fileObjectID)
        var calls = 0
        defer { store.setDocumentFilesWillPublish(nil) }
        store.setDocumentFilesWillPublish { incoming in
            calls += 1
            #expect(store.activeDocument?.lastKnownRevision == original.lastKnownRevision)
            #expect(incoming.first?.document.lastKnownRevision == replacement.lastKnownRevision)
        }
        store.updateActiveDocument { _ in replacement }
        #expect(calls == 1)
    }
}
