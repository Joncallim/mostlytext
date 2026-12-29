import FileCore

extension ExternalFileController {
    /// Apply one completed Undo or Redo from this window. A transition in
    /// flight still owns its recovery data, so keep the ordinary dirty path
    /// until its own reconciliation can decide what was committed.
    func applyHistory(_ text: String, from source: ObjectIdentifier) {
        guard !disposed, ownsActiveTab, let model, let document = model.activeDocument,
              let editor = boundEditor, ObjectIdentifier(editor) == source else { return }
        let canReconcile = !model.saveRequiresWindow && !isComposing && pendingClose == nil
            && recoveryRetryAction == nil && pendingMove == nil && moveRollback == nil
            && unpublishedCleanMove == nil && sidebarMove == nil && !isPreparingObservedMove
            && awaitingMoveReadGeneration == nil && deferredMoveGeneration == nil
        let replacement = canReconcile ? document.replayingHistory(text: text) : document.edited(text: text)
        model.tabStore.updateActiveDocument { _ in replacement }
        if replacement.state == .clean {
            removeRecovery(for: replacement)
            coordinator?.scheduleSaveSession()
        }
    }

    /// A failed write still needs a retry when its exact dirty document is retained in an inactive tab.
    func isRetainedRecoveryPersist(_ document: FileDocument, generation: UInt) -> Bool {
        guard !disposed, lifecycleGeneration == generation, let model else { return false }
        return model.tabStore.tabs.contains { tab in
            let live = tab.document
            return live.id == document.id && live.recoveryEpoch == document.recoveryEpoch
                && live.mutationGeneration == document.mutationGeneration
                && live.text.isExactlyEqual(to: document.text) && live.state != .clean
        }
    }

    func matchesRecoveryPersistRetry(_ document: FileDocument, generation: UInt) -> Bool {
        guard case let .persist(retry, retryGeneration)? = recoveryRetryAction else { return false }
        return retryGeneration == generation && retry.id == document.id
            && retry.recoveryEpoch == document.recoveryEpoch
            && retry.mutationGeneration == document.mutationGeneration
            && retry.text.isExactlyEqual(to: document.text)
    }
}
