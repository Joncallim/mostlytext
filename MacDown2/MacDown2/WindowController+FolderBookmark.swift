import FileTree
import Foundation
import Workspace

extension WindowController {
    /// Data to carry across a failed resolution. Neither this opaque
    /// bookmark nor the display alias is a live folder selection.
    struct UnresolvedSessionFolder {
        let tabID: UUID
        let data: Data
        let alias: URL?
    }

    /// Recovery can suspend. A folder request, explicit clear or change
    /// on disk may arrive during that gap without another session save.
    /// Obtain the live reference once, after verifying the tab at commit.
    func recordWithCurrentFolder(_ original: TabRecord) -> TabRecord {
        var record = original
        let folder = sessionFolderBookmark(for: record.id)
        record.folderRootBookmark = folder?.data
        record.folderRootAlias = folder?.alias
        return record
    }

    /// The path shown in the sidebar is not authority to bookmark its
    /// current target. A queued selection or the applied tree must still
    /// own both paths, including after bookmark creation.
    func sessionFolderBookmark(for tabID: UUID) -> (data: Data, alias: URL?)? {
        guard let root = model.folderURL?.standardizedFileURL else {
            // Even an explicit request for no folder supersedes an unresolved
            // launch reference. Never fall back here from a rejected live root.
            guard let previous = unresolvedSessionFolder, previous.tabID == tabID,
                  workspaceRootRequestGeneration == 0, model.folderAssociationRevision == 0,
                  fileTreeModel.root == nil else { return nil }
            return (previous.data, previous.alias)
        }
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
              let data = try? FolderBookmark.capture(access),
              let resolved = FolderBookmark.resolve(data, stale: &stale),
              FileTreeRootIdentity(url: resolved) == identity, selected.isCurrent else { return nil }
        return (data, root)
    }
}

/// Snapshot the user's directory before dispatch. Two separately valid paths
/// are insufficient if the bookmark and the visible alias now lead apart.
struct SelectedFolder {
    let root: URL?
    let access: URL?
    let identity: FileTreeRootIdentity?

    init(_ url: URL?, accessURL: URL?) {
        root = url?.standardizedFileURL
        access = accessURL?.standardizedFileURL
        identity = root.flatMap { FileTreeRootIdentity(url: $0) }
    }

    var isCurrent: Bool {
        guard let root else { return access == nil }
        guard let identity, FileTreeRootIdentity(url: root) == identity else { return false }
        guard let access, access != root else { return true }
        return FileTreeRootIdentity(url: access) == identity
    }
}
