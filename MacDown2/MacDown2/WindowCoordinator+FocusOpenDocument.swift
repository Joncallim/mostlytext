import AppKit
import FileCore
import Foundation

struct FolderOpenContext {
    let root: URL?
    let accessURL: URL?
    let selectionURL: URL?
    let renameURL: URL?

    /// A nested URL cannot be selected before its parent rows exist.
    /// Load through the destination's own tree and keep the original
    /// document and folder authoritative across those reads.
    @MainActor
    func selectRow(in controller: WindowController, whileCurrent: @MainActor () -> Bool) async -> Bool {
        let tree = controller.fileTreeModel
        if let selectionURL, !tree.containsCurrentNode(selectionURL) {
            let context = tree.beginOperation()
            let rootRequest = controller.workspaceRootRequestGeneration
            let association = controller.model.folderAssociationRevision
            let document = controller.model.tabStore.activeIdentityRevision
            func current() -> Bool {
                !Task.isCancelled && !controller.isClosed && tree.isCurrent(context)
                    && tree.root == root?.standardizedFileURL && tree.selectedRootIsCurrent
                    && controller.workspaceRootRequestGeneration == rootRequest
                    && controller.workspaceTreeRootAppliedGeneration == rootRequest
                    && controller.model.folderAssociationRevision == association
                    && controller.model.tabStore.activeIdentityRevision == document
                    && whileCurrent()
            }
            let result = await tree.revealResult(selectionURL, shouldSelect: current)
            guard current(), result != .superseded else { return false }
            // Filtering may hide a valid document. Do not start a rename
            // or attach an action to an invisible path.
            guard result == .selected else { return true }
        } else {
            tree.selectedURL = selectionURL
        }
        tree.renamingURL = renameURL
        return true
    }
}

extension WindowCoordinator {
    /// Opening a file that is already open focuses its window. When a specific
    /// encoding was asked for, the document is re-read with it through the
    /// window's own reopen path, which guards unsaved changes.
    @discardableResult
    func focus(
        _ existing: WindowController,
        for url: URL,
        folder: FolderOpenContext,
        encoding: FileEncodingMetadata?,
        applicationOpenGeneration: UInt? = nil,
        shouldContinue: (@MainActor () -> Bool)? = nil
    ) async -> Bool {
        guard shouldContinue?() ?? true else { return false }
        guard let coordinator = existing.coordinator,
              coordinator.controllers.contains(where: { $0 === existing }),
              !existing.isClosed,
              let window = existing.window
        else { return false }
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
            else { return false }
            existing.model.setFolderRoot(root)
        }
        guard shouldContinue?() ?? true,
              coordinator.controllers.contains(where: { $0 === existing }),
              !existing.isClosed,
              existing.window === window
        else { return false }
        // An open may have waited for another reader of this document. A newer
        // folder choice in its destination owns the tree, even while loading.
        if let root = folder.root?.standardizedFileURL,
           existing.fileTreeModel.root == root, existing.model.folderURL == root,
           existing.workspaceRootRequestGeneration == existing.workspaceTreeRootAppliedGeneration,
           existing.fileTreeModel.selectedRootIsCurrent {
            guard await folder.selectRow(in: existing, whileCurrent: {
                (shouldContinue?() ?? true) && existing.window === window
                    && coordinator.controllers.contains { $0 === existing }
            }) else { return false }
        }
        // Applying a folder root above may also have yielded to a new editor.
        guard newerKeyWindow(than: applicationOpenGeneration) == nil else {
            recentFileDocuments.record(url, loaded: existing.model.activeDocument?.lastKnownRevision)
            return false
        }
        window.tabGroup?.selectedWindow = window
        window.makeKeyAndOrderFront(nil)
        recentFileDocuments.record(url, loaded: existing.model.activeDocument?.lastKnownRevision)
        if let encoding {
            guard shouldContinue?() ?? true else { return false }
            await existing.reopenDocument(withEncoding: encoding.encoding)
        }
        return true
    }
}
