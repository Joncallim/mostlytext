import FileTree
import Foundation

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
