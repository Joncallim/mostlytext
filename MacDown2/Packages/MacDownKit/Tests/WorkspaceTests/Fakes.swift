import FileCore
import Foundation
import Workspace

@MainActor
final class FakeStateStore: WorkspaceStateStoring {
    var sidebarVisible: Bool = true
    var sidebarSectionExpanded: [String: Bool] = [:]
    var sidebarSectionOrder: [String] = []
    var previewReadingPositions: [UUID: PreviewReadingPosition] = [:]
    var editorReadingPositions: [UUID: EditorReadingPosition] = [:]
}

@MainActor
final class FakeSessionStore: WorkspaceSessionStoring {
    private(set) var savedSession: WorkspaceSession?

    func loadSession() -> WorkspaceSession? {
        savedSession
    }

    func saveSession(_ session: WorkspaceSession) {
        savedSession = session
    }
}

/// One fixture per Swift Testing case. A fake session alone still lets an edited
/// document publish recovery to the account's default Application Support folder.
final class WorkspaceTestStorage: Sendable {
    private let directory: URL
    let buffer: RecoveryBuffer

    init() {
        directory = temporaryDirectory()
        buffer = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
    }

    func loadDocument(at url: URL, fileStore: FileStore = FileStore()) throws -> FileDocument {
        try FileDocument(fileURL: url, fileStore: fileStore, recoveryBuffer: buffer).load()
    }

    @MainActor
    func makeTabStore() -> TabStore {
        TabStore(sessionStore: FakeSessionStore(), recoveryBuffer: buffer)
    }

    deinit {
        cleanup(directory)
    }
}

func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func cleanup(_ url: URL) {
    try? FileManager.default.removeItem(at: url)
}
