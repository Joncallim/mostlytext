import FileCore
import Workspace

extension WindowCoordinator {
    func makeWindowModel(panel: (any FilePanelProviding)? = nil) -> WorkspaceModel {
        let tabStore = TabStore(sessionStore: NoOpSessionStore(), recoveryBuffer: recoveryBuffer)
        let model = WorkspaceModel(
            tabStore: tabStore,
            stateStore: workspaceStateStore,
            layoutBroadcaster: sidebarLayoutBroadcaster,
            panel: panel ?? panelProvider
        )
        let publish: @MainActor () async -> Bool = { [weak self, weak model] in
            guard let self, let model,
                  let owner = controllers.first(where: { $0.model === model && !$0.isClosed }) else { return false }
            // Consume the change of name before capturing the session.
            // A late title observation must not spend the retry needed
            // for the file monitor's first read of the new location.
            owner.updateTitleAndEditedState()
            return await saveSessionResult(allowingSaveAsPublicationFor: model).persisted
        }
        model.setSaveAsSessionPublisher(publish)
        tabStore.setRenameSessionPublisher(publish)
        model.onDocumentWritten = { [weak self] rewrite in self?.recentFileDocuments.noteWrite(rewrite) }
        return model
    }

    /// The one way a coordinator-owned document window controller is built
    /// around a freshly made `WorkspaceModel` (open, new, and restore paths).
    func makeWindowController(model: WorkspaceModel, restoringInBackground: Bool = false) -> WindowController {
        WindowController(
            model: model,
            coordinator: self,
            themeController: themeController,
            grammarRegistry: grammarRegistry,
            fileTreePreferences: fileTreePreferences,
            restoringInBackground: restoringInBackground
        )
    }
}

extension WindowCoordinator {
    func publicationFailure(
        for model: WorkspaceModel?, original: WorkspaceTab?, committing: Bool = false
    ) -> SessionSaveResult? {
        guard includesDestination(of: model, original: original) else { return .sessionPublicationFailed }
        // A rename may already be on disk while a window or folder
        // bookmark still names its old location. Check before taking
        // the Quit snapshot and again after the recovery wait. The
        // move must remain free to publish its own destination.
        if terminationSaveInProgress, model == nil {
            if documentHandoffs.hasPendingMove || controllers.contains(where: {
                !$0.isClosed && $0.externalFileController.isPreparingObservedMove
            }) {
                return .sessionPublicationFailed
            }
            if let owner = controllers.first(where: {
                !$0.isClosed && $0.externalFileController.pendingMoveRetryEpoch != nil
            }) {
                return .pendingRecoveryCleanup(owner)
            }
            // If Save As still owns a cleanup retry, let it finish first.
            if let owner = controllers.first(where: {
                !$0.isClosed && $0.externalFileController.awaitsObservedMoveRead
            }) {
                if owner.model.hasPendingRecoveryCleanup {
                    return .pendingRecoveryCleanup(owner)
                }
                return .sessionPublicationFailed
            }
        }
        // A clean save can still fail cleanup without changing the captured
        // document. Quit needs a settled owner at commit. Keep the saving
        // model free to publish its own destination during this interval.
        if committing, terminationSaveInProgress, model == nil,
           let saving = controllers.first(where: { $0.model.saveRequiresWindow }) {
            return .pendingRecoveryCleanup(saving)
        }
        return pendingCleanup(excluding: model, includingPeers: true).map(SessionSaveResult.pendingRecoveryCleanup)
    }

    /// A Retry button must not consume a different operation that arrived
    /// while the alert was open. Use the same queue as the window's Retry.
    func terminationRecoveryRetry(for target: WindowController?) -> @MainActor () async -> Void {
        guard let target, let epoch = target.externalFileController.pendingMoveRetryEpoch else {
            return { [weak target] in await target?.model.retryRecoveryCleanup() }
        }
        return { [weak self, weak target] in
            guard let self, let target, !target.isClosed,
                  controllers.contains(where: { $0 === target }) else { return }
            let observer = target.externalFileController
            guard !observer.isPreparingObservedMove, observer.pendingMoveRetryEpoch == epoch else { return }
            observer.retryRecoveryCleanup()
            await observer.drainRecovery()
        }
    }

    /// Native windows contribute exactly their first tab. If a window
    /// disappears during a write, a retry without it cannot acknowledge
    /// recovery for the missing document.
    private func includesDestination(of model: WorkspaceModel?, original: WorkspaceTab?) -> Bool {
        guard let model else { return true }
        guard let original, let live = model.tabStore.tabs.first,
              controllers.contains(where: { $0.model === model && !$0.isClosed }) else { return false }
        return live.id == original.id && live.document.id == original.document.id
            && live.document.recoveryEpoch == original.document.recoveryEpoch
    }

    /// Only an explicit destination write can share a snapshot with a
    /// peer already waiting to publish its live file. Each window still
    /// owns its own recovery work and must complete its own retry.
    func pendingCleanup(
        excluding publishingModel: WorkspaceModel?, includingPeers: Bool = false
    ) -> WindowController? {
        controllers.first { owner in
            guard owner.model !== publishingModel, owner.model.hasPendingRecoveryCleanup else { return false }
            guard includingPeers, publishingModel != nil, !owner.isClosed else { return true }
            return !owner.model.awaitsPublicationOfLiveDestination
        }
    }
}
