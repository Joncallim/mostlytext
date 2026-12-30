import FileCore

extension ExternalFileController {
    /// Resolve an explicit Retry after prior queued work finishes.
    /// A new edit on the same tab is allowed. A different tab, epoch,
    /// watcher binding or Retry owner cannot inherit this write.
    func retryRetainedDraft(_ failed: FileDocument, generation: UInt) async {
        guard !disposed, generation == lifecycleGeneration,
              matchesRecoveryPersistRetry(failed, generation: generation),
              let live = model?.tabStore.tabs.first(where: { tab in
                  let value = tab.document
                  return value.recoveryBuffer === failed.recoveryBuffer &&
                      value.recoveryEpoch == failed.recoveryEpoch && value.id.utf8.elementsEqual(failed.id.utf8)
              })?.document else { return }
        guard live.state != .clean else {
            recoveryRetryAction = nil
            if case .recoveryCleanup = notice {
                notice = .none
            }
            await model?.retryClosePublication(for: live)
            return
        }
        let action = RecoveryAction.persist(live, generation)
        recoveryRetryAction = action
        await performRecoveryPersist(live, generation: generation, action: action)
    }

    /// A retained inactive draft can own its own failed write.
    func isRetainedRecoveryPersist(_ document: FileDocument, generation: UInt) -> Bool {
        guard !disposed, lifecycleGeneration == generation, let model else { return false }
        return model.tabStore.tabs.contains { tab in
            let live = tab.document
            return live.recoveryBuffer === document.recoveryBuffer && live.id.utf8.elementsEqual(document.id.utf8)
                && live.recoveryEpoch == document.recoveryEpoch
                && live.mutationGeneration == document.mutationGeneration
                && live.text.isExactlyEqual(to: document.text) && live.state != .clean
        }
    }

    func matchesRecoveryPersistRetry(_ document: FileDocument, generation: UInt) -> Bool {
        guard case let .persist(retry, retryGeneration)? = recoveryRetryAction else { return false }
        return retryGeneration == generation && retry.recoveryBuffer === document.recoveryBuffer
            && retry.id.utf8.elementsEqual(document.id.utf8)
            && retry.recoveryEpoch == document.recoveryEpoch
            && retry.mutationGeneration == document.mutationGeneration
            && retry.text.isExactlyEqual(to: document.text)
    }
}
