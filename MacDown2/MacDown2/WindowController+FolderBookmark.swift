import FileTree
import Foundation

extension WindowController {
    /// The path shown in the sidebar is not authority to bookmark its
    /// current target. A queued selection or the applied tree must still
    /// own both paths, including after bookmark creation.
    func sessionFolderBookmark() -> (data: Data, alias: URL)? {
        guard let root = model.folderURL?.standardizedFileURL else { return nil }
        let selected: SelectedFolder
        if workspaceTreeRootAppliedGeneration == workspaceRootRequestGeneration {
            guard fileTreeModel.root == root, let admitted = fileTreeModel.selectedRootIdentity,
                  let access = fileTreeModel.rootAccessURL else { return nil }
            selected = SelectedFolder(root, accessURL: access)
            guard selected.identity == admitted else { return nil }
        } else {
            guard let request = workspaceRootSelection, request.root == root else { return nil }
            selected = request
        }
        guard selected.isCurrent, let identity = selected.identity else { return nil }
        let access = (selected.access ?? root).resolvingSymlinksInPath().standardizedFileURL
        let scope = FolderAccessScope(url: access)
        defer { _ = scope }
        var stale = false
        guard FileTreeRootIdentity(url: access) == identity,
              let data = try? access.bookmarkData(options: .withSecurityScope),
              let resolved = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                      relativeTo: nil, bookmarkDataIsStale: &stale),
              FileTreeRootIdentity(url: resolved) == identity, selected.isCurrent else { return nil }
        return (data, root)
    }
}
