import AppKit
import FileTree

extension WindowCoordinator {
    /// Resolve the origin on the button's actor turn, before a task, window
    /// switch or root rebuild can substitute another document or directory.
    @discardableResult
    func openTreeItem(
        _ url: URL, in model: FileTreeModel, createdBy creation: FileTreeOperationContext? = nil
    ) -> Task<Void, Never>? {
        guard let owner = fileTreeOriginController(for: model), let window = owner.window,
              let root = model.root, let access = model.rootAccessURL, let selection = WorkspaceFileSelection(url)
        else { return nil }
        let generation = owner.workspaceRootRequestGeneration
        let context = creation ?? model.beginOperation()
        let current: @MainActor () -> Bool = { [self] in
            !Task.isCancelled && fileTreeOriginController(for: model) === owner
                && owner.window === window && owner.workspaceRootRequestGeneration == generation
                && owner.workspaceTreeRootAppliedGeneration == generation
                && model.isCurrent(context) && model.root == root
                && model.rootAccessURL == access && model.selectedRootIsCurrent && selection.isCurrent
                && (creation == nil || model.pendingOpenURL == url)
        }
        guard current() else { return nil }
        return Task {
            defer {
                if creation != nil, model.isCurrent(context), model.pendingOpenURL == url {
                    model.pendingOpenURL = nil
                }
            }
            guard current() else { return }
            await openDocument(
                at: url, folderRoot: root, folderAccessURL: access,
                folderSelectionURL: url, folderRenameURL: creation == nil ? nil : url,
                relativeTo: window, shouldContinue: current, useAmbientWindow: false,
                admitting: { selection.admits($0) }
            )
        }
    }

    /// The destination tab owns the rename field for a new document. Keep
    /// its source row pending only while that specific open is outstanding.
    func selectCreatedItem(
        _ url: URL, directory: Bool, in model: FileTreeModel, context: FileTreeOperationContext
    ) {
        guard let owner = fileTreeOriginController(for: model),
              owner.workspaceTreeRootAppliedGeneration == owner.workspaceRootRequestGeneration,
              model.isCurrent(context), model.selectedRootIsCurrent else { return }
        model.selectedURL = url
        model.renamingURL = directory ? url : nil
        guard !directory else { return }
        model.pendingOpenURL = url
        if openTreeItem(url, in: model, createdBy: context) == nil {
            model.pendingOpenURL = nil
        }
    }
}
