import FileCore
import Foundation
import Testing
@testable import Workspace

@MainActor
@Suite("Recovery read failures during session restore")
struct DraftAdmissionTests {
    enum Backing: CaseIterable { case untitled, available, missing }

    @Test(arguments: Backing.allCases)
    func unreadableDraftIsNeverReplacedWithACleanOrShorterSession(_ backing: Backing) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("disk.md")
        let url = backing == .untitled ? nil : file
        if backing == .available {
            try Data("saved".utf8).write(to: file)
        }
        let buffer = RecoveryBuffer(recoveryDirectory: root.appendingPathComponent("Recovery"))
        let sessionURL = root.appendingPathComponent("session.json")
        let store = WorkspaceSessionStore(fileURL: sessionURL)
        let draft = "\u{feff}e\u{301}\r\n本文"
        let id = url?.standardizedFileURL.absoluteString ?? UUID().uuidString
        let epoch = try await buffer.mintRecoveryEpoch()
        try #require(await buffer.saveCurrentLifetime(content: draft, for: id, version: 1, epoch: epoch))
        let payload = await buffer.recoveryLocation(for: id, epoch: epoch)
        let record = TabRecord(id: UUID(), fileURL: url, untitledDocumentID: url == nil ? id : nil,
                               documentRecoveryEpoch: epoch, cursorPosition: 4)
        try #require(store.saveSessionVerified(WorkspaceSession(tabs: [record], activeTabID: record.id)))
        let sessionBytes = try Data(contentsOf: sessionURL)
        let original = try Data(contentsOf: payload)
        try Data([0xFF]).write(to: payload)
        let restarted = TabStore(sessionStore: store, recoveryBuffer: buffer)
        await restarted.restoreSessionIfNeeded()
        #expect(restarted.tabs.isEmpty)
        #expect(await !restarted.saveSession())
        #expect(try Data(contentsOf: sessionURL) == sessionBytes)
        #expect(try Data(contentsOf: payload) == Data([0xFF]))
        try original.write(to: payload)
        await restarted.restoreSessionIfNeeded()
        let restored = try #require(restarted.tabs.first)
        #expect(restored.id == record.id)
        #expect(restored.document.recoveryEpoch == epoch)
        #expect(restored.document.text.utf8.elementsEqual(draft.utf8))
        #expect(restored.document.state == .dirty)
        #expect(await restarted.saveSession())
        if backing == .available {
            #expect(try Data(contentsOf: file) == Data("saved".utf8))
        }
    }

    @Test(arguments: [false, true])
    func deniedRecoveryDirectoryIsNotAnAbsentDraft(_ exact: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("Recovery")
        let buffer = RecoveryBuffer(recoveryDirectory: dir)
        let id = UUID().uuidString
        let epoch = try await buffer.mintRecoveryEpoch()
        try #require(await buffer.saveCurrentLifetime(content: "draft", for: id, version: 1, epoch: epoch))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path) }
        await #expect(throws: (any Error).self) {
            try await buffer.load(for: id, epoch: exact ? epoch : nil)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
        #expect(try await buffer.load(for: id, epoch: exact ? epoch : nil) == "draft")
    }
}

extension DraftAdmissionTests {
    @Test(arguments: [".notes.md", ".bad.recovery.md", ".recovery copy.md"])
    func aBackupWithTheSamePrefixIsNeverARecoveryCandidate(_ suffix: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let buffer = RecoveryBuffer(recoveryDirectory: root)
        let id = UUID().uuidString
        let epoch = try await buffer.mintRecoveryEpoch()
        try #require(await buffer.saveCurrentLifetime(content: "original", for: id, version: 1, epoch: epoch))
        let payload = await buffer.recoveryLocation(for: id, epoch: epoch)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 100)],
                                              ofItemAtPath: payload.path)
        let prefix = try #require(payload.lastPathComponent.split(separator: ".").first)
        let other = root.appendingPathComponent(String(prefix) + suffix)
        try Data("backup".utf8).write(to: other)
        #expect(try await buffer.load(for: id) == "original")
        try Data([0xFF]).write(to: other)
        #expect(try await buffer.load(for: id) == "original")
    }
}
