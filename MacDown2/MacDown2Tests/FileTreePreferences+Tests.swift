import FileCore
import FileTree
import Foundation
import Workspace

/// A coordinator may refresh, drop or rewrite recent bookmarks at init.
/// Test windows must never consult the installed application's preferences.
@MainActor
final class TestFileTreeStore: FileTreePreferenceStoring {
    var filter = FileTreeFilter()
    var opensOnSingleClick = false
    var recentRootBookmarks: [Data] = []
    var recentFileBookmarks: [Data] = []
}

extension FileTreePreferences {
    static func isolated() -> FileTreePreferences {
        FileTreePreferences(store: TestFileTreeStore())
    }
}

/// Share sidebar updates within a coordinator without reaching the
/// development workspace domain or inheriting another window's state.
@MainActor
final class TestWorkspaceStateStore: WorkspaceStateStoring {
    var sidebarVisible = true
    var sidebarSectionExpanded: [String: Bool] = [:]
    var sidebarSectionOrder: [String] = []
    var previewReadingPositions: [UUID: PreviewReadingPosition] = [:]
    var editorReadingPositions: [UUID: EditorReadingPosition] = [:]
}

extension RecoveryBuffer {
    /// Opening even a clean file can publish a recovery fence. Keep each
    /// test coordinator in the same disposable area as its other data.
    static func isolatedForTest() -> RecoveryBuffer {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        return RecoveryBuffer(recoveryDirectory: directory)
    }
}
