import AppKit
import FileCore
import TextSearch

final class FolderSearchRequestToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    func cancel() {
        lock.withLock { cancelled = true }
    }
}

struct FolderSearchRequestGate {
    private var generation: UInt = 0

    mutating func begin() -> UInt {
        generation &+= 1
        return generation
    }

    func owns(_ requestedGeneration: UInt) -> Bool {
        generation == requestedGeneration
    }
}

/// A row selected before a file load or layout pass must yield to a
/// newer edit. A window can already be dirty when the row is selected.
struct FolderRevealTarget {
    let tabID: UUID
    let generation: UInt
    let epoch: UUID
    let editorRevision: UInt64?
    private let folderRequest: UInt
    private let folderRevision: UInt

    @MainActor
    init?(controller: WindowController, tabID: UUID) {
        guard let tab = controller.model.tabStore.tabs.first(where: { $0.id == tabID }) else { return nil }
        self.tabID = tabID
        generation = tab.document.mutationGeneration
        epoch = tab.document.recoveryEpoch
        folderRequest = controller.workspaceRootRequestGeneration
        folderRevision = controller.model.folderAssociationRevision
        editorRevision = controller.editorStore.existingSystem(for: tabID.uuidString)?.contentRevision
    }

    @MainActor
    func hasSameFolder(in controller: WindowController) -> Bool {
        folderRequest == controller.workspaceRootRequestGeneration
            && folderRevision == controller.model.folderAssociationRevision
    }

    @MainActor
    func isCurrent(in controller: WindowController, for id: UUID) -> Bool {
        guard tabID == id, let live = Self(controller: controller, tabID: id) else { return false }
        return generation == live.generation && epoch == live.epoch
            && (editorRevision == nil || editorRevision == live.editorRevision)
    }
}

struct PendingFolderSearchReveal {
    let generation: UInt
    let navigationRevision: UInt
    let range: NSRange
    let controllerID: ObjectIdentifier
    let target: FolderRevealTarget?
    let originControllerID: ObjectIdentifier?
    let originGeneration: UInt?
    let originLexicalRoot: URL?
    let originAccessRoot: URL?
    let originResult: FolderSearchModel.PresentedResult?
    let selection: WorkspaceFileSelection?

    init(
        generation: UInt,
        navigationRevision: UInt,
        range: NSRange,
        controllerID: ObjectIdentifier,
        target: FolderRevealTarget? = nil,
        originControllerID: ObjectIdentifier? = nil,
        originGeneration: UInt? = nil,
        originLexicalRoot: URL? = nil,
        originAccessRoot: URL? = nil,
        originResult: FolderSearchModel.PresentedResult? = nil,
        selection: WorkspaceFileSelection? = nil
    ) {
        self.generation = generation
        self.navigationRevision = navigationRevision
        self.range = range
        self.controllerID = controllerID
        self.target = target
        self.originControllerID = originControllerID
        self.originGeneration = originGeneration
        self.originLexicalRoot = originLexicalRoot
        self.originAccessRoot = originAccessRoot
        self.originResult = originResult
        self.selection = selection ?? originResult.flatMap { WorkspaceFileSelection(search: $0) }
    }
}

/// Identity of the window and folder that produced a clicked search row.
/// Capture this in the button action, before its asynchronous open is queued.
@MainActor
struct FolderSearchOrigin {
    let controller: WindowController
    let generation: UInt
    let lexicalRoot: URL
    let accessRoot: URL
    /// Present for a clicked sidebar row. Direct, non-row callers can still
    /// use the existing root-only origin checks.
    let presentedResult: FolderSearchModel.PresentedResult?
    let selection: WorkspaceFileSelection?

    init(
        controller: WindowController,
        generation: UInt,
        lexicalRoot: URL,
        accessRoot: URL,
        presentedResult: FolderSearchModel.PresentedResult? = nil
    ) {
        self.controller = controller
        self.generation = generation
        self.lexicalRoot = lexicalRoot
        self.accessRoot = accessRoot
        self.presentedResult = presentedResult
        selection = presentedResult.flatMap { WorkspaceFileSelection(search: $0) }
    }

    var isCurrent: Bool {
        !controller.isClosed
            && controller.workspaceRootRequestGeneration == generation
            && controller.folderSearchModel.root == accessRoot
            && (controller.folderSearchModel.lexicalRoot ?? accessRoot) == lexicalRoot
            && controller.fileTreeModel.selectedRootIsCurrent
            && controller.fileTreeModel.root == lexicalRoot
            && controller.fileTreeModel.rootAccessURL == accessRoot
            && (presentedResult.map { controller.folderSearchModel.isCurrentResult($0) && selection?.isCurrent == true }
                ?? true)
    }

    func matches(lexicalRoot: URL, accessRoot: URL?) -> Bool {
        isCurrent && self.lexicalRoot == lexicalRoot && self.accessRoot == accessRoot
    }
}

/// Opens a folder-search result and reveals the matched range (EPIC-22
/// §6.16, Slice 7b) — reuses the existing document-open path
/// (`openDocument(at:folderRoot:...)`, the same one Quick Open and the
/// file tree already route through) rather than inventing a third opening
/// mechanism, per §6.15's own precedent.
extension WindowCoordinator {
    /// A disk range may no longer be a hit in an existing editor. Retain
    /// valid hits in edited documents without clamping a stale selection.
    func openFolderSearchResult(
        relativePath: String,
        root: URL,
        folderAccessURL: URL?,
        range: NSRange,
        origin: FolderSearchOrigin? = nil
    ) async {
        guard origin?.matches(lexicalRoot: root, accessRoot: folderAccessURL) ?? true else { return }
        let url = root.appendingPathComponent(relativePath)
        guard origin?.selection.map({ $0.url == url }) != false else { return }
        let navigationRevision = folderSearchNavigationDidChange()
        let requestGeneration = folderSearchRequestGate.begin()
        let requestToken = FolderSearchRequestToken()
        var target: FolderRevealTarget?
        if let owner = controllerForDocument(url: url), let id = owner.model.tabStore.tabID(forFileURL: url) {
            guard owner.editorStore.existingSystem(for: id.uuidString)?.textView.hasMarkedText() != true else { return }
            target = FolderRevealTarget(controller: owner, tabID: id)
            if let origin, origin.presentedResult != nil {
                guard let target, await origin.containsHit(range, in: owner, target: target) else { return }
            }
        }
        // A live tab alone does not prove its focus succeeded. A newer
        // root or row selection can supersede the folder step during a read.
        let isCurrent: @MainActor @Sendable () -> Bool = { [self] in
            folderSearchRequestIsCurrent(requestGeneration, navigationRevision: navigationRevision,
                                         token: requestToken, origin: origin)
        }
        guard isCurrent() else { return }
        var admitted: FolderRevealTarget?
        var opened: WindowController?
        await withTaskCancellationHandler {
            await openDocument(
                at: url, folderRoot: root, folderAccessURL: folderAccessURL,
                folderSelectionURL: url, relativeTo: origin?.controller.window,
                shouldContinue: isCurrent,
                useAmbientWindow: origin == nil,
                admitting: { owner in
                    guard target?.hasSameFolder(in: owner) != false, origin?.selection?.admits(owner) != false,
                          origin?.admitsResult(in: owner, target: target) != false,
                          let id = owner.model.tabStore.tabID(forFileURL: url) else { return false }
                    // Showing a new window can synchronously start an edit.
                    // Remember what was admitted before making it key.
                    admitted = FolderRevealTarget(controller: owner, tabID: id)
                    return admitted != nil
                },
                didOpen: { opened = $0 }
            )
        } onCancel: {
            requestToken.cancel()
        }
        guard isCurrent(), let controller = opened, controllerForDocument(url: url) === controller,
              let tabID = controller.model.tabStore.tabID(forFileURL: url),
              origin?.selection?.admits(controller) != false,
              admitted?.isCurrent(in: controller, for: tabID) == true,
              let latest = FolderRevealTarget(controller: controller, tabID: tabID)
        else { return }

        revealFolderMatch(
            latest, in: controller, generation: requestGeneration,
            range: range, origin: origin
        )
    }

    private func revealFolderMatch(
        _ target: FolderRevealTarget, in controller: WindowController, generation: UInt,
        range: NSRange, origin: FolderSearchOrigin?
    ) {
        let tabID = target.tabID
        let navigation = folderSearchNavigationRevision
        if !attemptFolderSearchReveal(
            tabID: tabID,
            generation: generation,
            range: range,
            controller: controller
        ) {
            pendingFolderSearchReveals[tabID] = PendingFolderSearchReveal(
                generation: generation,
                navigationRevision: navigation,
                range: range,
                controllerID: ObjectIdentifier(controller),
                target: target,
                originControllerID: origin.map { ObjectIdentifier($0.controller) },
                originGeneration: origin?.generation,
                originLexicalRoot: origin?.lexicalRoot,
                originAccessRoot: origin?.accessRoot,
                originResult: origin?.presentedResult,
                selection: origin?.selection
            )
        }
    }

    /// Called after an editor pane mounts and whenever its layout changes.
    /// Delayed background-tab attachment therefore keeps the request alive
    /// without a fixed retry count or timeout.
    func folderSearchEditorLayoutChanged(tabID: String) {
        afterFolderSearchEditorLayoutChange?()
        guard let tabUUID = UUID(uuidString: tabID),
              let pending = pendingFolderSearchReveals[tabUUID],
              folderSearchRequestGate.owns(pending.generation),
              folderSearchNavigationRevision == pending.navigationRevision,
              pendingFolderSearchOriginIsCurrent(pending),
              let controller = controllers.first(where: {
                  ObjectIdentifier($0) == pending.controllerID
                      && $0.model.tabStore.activeTabID == tabUUID
              })
        else { return }
        pendingFolderSearchReveals.removeValue(forKey: tabUUID)
        guard pending.target?.hasSameFolder(in: controller) != false,
              pending.target?.isCurrent(in: controller, for: tabUUID) != false else { return }
        if let result = pending.originResult {
            guard result.match.matchesIndexedParent(under: result.lexicalRoot),
                  pending.selection?.admits(controller) == true else { return }
        }
        if attemptFolderSearchReveal(
            tabID: tabUUID,
            generation: pending.generation,
            range: pending.range,
            controller: controller
        ) {
            return
        }
        pendingFolderSearchReveals[tabUUID] = pending
    }

    private func folderSearchOriginIsCurrent(_ origin: FolderSearchOrigin?) -> Bool {
        guard let origin else { return true }
        return origin.isCurrent && controllers.contains { $0 === origin.controller }
    }

    private func folderSearchRequestIsCurrent(
        _ generation: UInt,
        navigationRevision: UInt,
        token: FolderSearchRequestToken,
        origin: FolderSearchOrigin?
    ) -> Bool {
        folderSearchRequestGate.owns(generation)
            && folderSearchNavigationRevision == navigationRevision
            && !token.isCancelled
            && !Task.isCancelled
            && folderSearchOriginIsCurrent(origin)
    }

    private func pendingFolderSearchOriginIsCurrent(_ pending: PendingFolderSearchReveal) -> Bool {
        guard let originID = pending.originControllerID else { return true }
        return controllers.contains { controller in
            ObjectIdentifier(controller) == originID
                && !controller.isClosed
                && controller.workspaceRootRequestGeneration == pending.originGeneration
                && controller.fileTreeModel.selectedRootIsCurrent
                && controller.fileTreeModel.root == pending.originLexicalRoot
                && controller.fileTreeModel.rootAccessURL == pending.originAccessRoot
                && (pending.originResult.map { result in
                    controller.folderSearchModel.isCurrentResult(result)
                } ?? true)
        }
    }

    /// Invalidates a deferred folder-search reveal when a newer user-driven
    /// navigation command targets an editor. The revision is captured before
    /// the asynchronous open begins, so navigation during file loading also
    /// wins over the eventual reveal.
    @discardableResult
    func folderSearchNavigationDidChange() -> UInt {
        folderSearchNavigationRevision &+= 1
        pendingFolderSearchReveals.removeAll()
        return folderSearchNavigationRevision
    }

    func folderSearchNavigationIsCurrent(_ revision: UInt) -> Bool {
        folderSearchNavigationRevision == revision
    }

    private func attemptFolderSearchReveal(
        tabID: UUID,
        generation: UInt,
        range: NSRange,
        controller: WindowController
    ) -> Bool {
        // Marked text is a newer editing intent. Consume the request,
        // including on an unmounted view, so layout cannot replay it later.
        guard let textSystem = controller.editorStore.existingSystem(for: tabID.uuidString) else { return false }
        guard !textSystem.textView.hasMarkedText() else { return true }
        guard folderSearchRequestGate.owns(generation),
              controller.window?.isVisible == true,
              controller.model.tabStore.activeTabID == tabID,
              textSystem.textView.window != nil,
              !textSystem.textView.bounds.isEmpty,
              folderSearchRequestGate.owns(generation)
        else { return false }
        // An editor can be mounted while a different model revision is
        // waiting for view synchronization. Never reveal another text's range.
        guard let document = controller.model.activeDocument,
              textSystem.text.isExactlyEqual(to: document.text) else { return true }
        textSystem.revealSelection(utf16Range: range, flash: true, animated: true)
        return true
    }

    /// Whether any window has `url` open with edits not yet on disk (dirty,
    /// composing marked text, mid-close-prompt or in an external-change conflict).
    /// Replace in Folder must never rewrite such a file underneath its
    /// in-memory buffer.
    func hasUnsavedOpenDocument(at url: URL) -> Bool {
        controllers.contains { controller in
            controller.model.tabStore.tabs.contains { tab in
                guard tab.document.state != .clean
                    || controller.editorStore.existingSystem(for: tab.id.uuidString)?.textView.hasMarkedText() == true,
                    let fileURL = tab.document.fileURL else { return false }
                return PhysicalFileIdentity.matches(fileURL, url)
            }
        }
    }
}
