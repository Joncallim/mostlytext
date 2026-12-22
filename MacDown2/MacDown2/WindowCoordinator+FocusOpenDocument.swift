import AppKit
import FileCore
import Foundation

struct FolderOpenContext {
    let root: URL?
    let accessURL: URL?
    let selectionURL: URL?
    let renameURL: URL?
}

extension WindowCoordinator {
    /// Opening a file that is already open focuses its window. When a specific
    /// encoding was asked for, the document is re-read with it through the
    /// window's own reopen path, which guards unsaved changes.
    func focus(
        _ existing: WindowController,
        for url: URL,
        folder: FolderOpenContext,
        encoding: FileEncodingMetadata?,
        applicationOpenGeneration: UInt? = nil,
        shouldContinue: (@MainActor () -> Bool)? = nil
    ) async {
        guard shouldContinue?() ?? true else { return }
        guard let coordinator = existing.coordinator,
              coordinator.controllers.contains(where: { $0 === existing }),
              !existing.isClosed,
              let window = existing.window
        else { return }
        if let root = folder.root, existing.fileTreeModel.root == nil, existing.model.folderURL == nil,
           existing.workspaceRootRequestGeneration == 0 ||
           existing.workspaceRootRequestGeneration == existing.workspaceTreeRootAppliedGeneration {
            let association = existing.model.folderAssociationRevision
            let rootRequest = existing.workspaceRootRequestGeneration &+ 1
            await existing.setFileTreeRoot(root, accessURL: folder.accessURL) {
                (shouldContinue?() ?? true) && existing.model.folderAssociationRevision == association
                    && existing.window === window && coordinator.controllers.contains { $0 === existing }
            }
            guard shouldContinue?() ?? true,
                  existing.workspaceRootRequestGeneration == rootRequest,
                  existing.model.folderAssociationRevision == association,
                  existing.workspaceTreeRootAppliedGeneration == rootRequest,
                  existing.fileTreeModel.root == root.standardizedFileURL,
                  existing.fileTreeModel.selectedRootIsCurrent
            else { return }
            existing.model.setFolderRoot(root)
        }
        guard shouldContinue?() ?? true,
              coordinator.controllers.contains(where: { $0 === existing }),
              !existing.isClosed,
              existing.window === window
        else { return }
        // An open may have waited for another reader of this document. A newer
        // folder choice in its destination owns the tree, even while loading.
        if let root = folder.root?.standardizedFileURL,
           existing.fileTreeModel.root == root, existing.model.folderURL == root,
           existing.workspaceRootRequestGeneration == existing.workspaceTreeRootAppliedGeneration,
           existing.fileTreeModel.selectedRootIsCurrent {
            existing.fileTreeModel.selectedURL = folder.selectionURL
            existing.fileTreeModel.renamingURL = folder.renameURL
        }
        // Applying a folder root above may also have yielded to a new editor.
        guard newerKeyWindow(than: applicationOpenGeneration) == nil else {
            recentFileDocuments.record(url, loaded: existing.model.activeDocument?.lastKnownRevision)
            return
        }
        window.tabGroup?.selectedWindow = window
        window.makeKeyAndOrderFront(nil)
        recentFileDocuments.record(url, loaded: existing.model.activeDocument?.lastKnownRevision)
        if let encoding {
            guard shouldContinue?() ?? true else { return }
            await existing.reopenDocument(withEncoding: encoding.encoding)
        }
    }
}
