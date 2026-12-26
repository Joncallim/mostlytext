import FileTree
import Foundation
import TextSearch

/// A document action may outlive its row, file or parent directory.
/// Compare the path at dispatch, on each resumption and at publication.
/// The editor must also contain the object which was actually selected.
struct WorkspaceFileSelection {
    let url: URL
    private let file: SelectedFileIdentity
    private let parent: FileTreeRootIdentity
    private var searchedDigest: String?

    init?(_ url: URL) {
        guard let parent = FileTreeRootIdentity(url: url.deletingLastPathComponent()),
              let file = SelectedFileIdentity(url: url) else { return nil }
        self.url = url
        self.file = file
        self.parent = parent
    }

    init?(quickOpen row: IndexedPath, root: URL) {
        self.init(root.appendingPathComponent(row.relativePath))
        guard row.matchesIndexedParent(under: root) else { return nil }
    }

    init?(search row: FolderSearchModel.PresentedResult) {
        self.init(row.lexicalRoot.appendingPathComponent(row.match.relativePath))
        guard row.match.revision.fileObjectID == file.fileObjectID,
              row.match.matchesIndexedParent(under: row.lexicalRoot) else { return nil }
        searchedDigest = row.match.revision.sha256
    }

    var isCurrent: Bool {
        FileTreeRootIdentity(url: url.deletingLastPathComponent()) == parent
            && SelectedFileIdentity(url: url) == file
    }

    @MainActor
    func admits(_ controller: WindowController) -> Bool {
        guard isCurrent, let revision = controller.model.activeDocument?.lastKnownRevision,
              revision.fileObjectID == file.fileObjectID else { return false }
        // An in-place edit keeps the inode. A newly opened document must
        // still be based on the bytes the user saw in this search row.
        return searchedDigest == nil || searchedDigest == revision.sha256
    }
}
