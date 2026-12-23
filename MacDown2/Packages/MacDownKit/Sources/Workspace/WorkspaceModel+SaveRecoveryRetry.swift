import FileCore
import Foundation

@MainActor
extension WorkspaceModel {
    /// Replays only the exact lifetime whose post-publication cleanup failed.
    /// It can never retire a later Save As descendant by pathname alone.
    public func retryRecoveryCleanup() async {
        var failed = false
        let errorRevisionAtStart = errorRevision
        let pendingActions = pendingRecoveryCleanupActions
        for pending in pendingActions {
            guard await preserveEditedCleanupDocument(for: pending) else {
                failed = true
                continue
            }
            // Replay the CURRENT registration for this identity: a newer failure
            // may have replaced the payload this snapshot captured.
            guard let pending = pendingRecoveryCleanupActions.first(where: { $0 == pending }) else { continue }
            if let continuation = pendingSaveAsRecoveryContinuations[pending] {
                guard await advanceSaveAsRecoveryRetry(pending, continuation: continuation) else {
                    failed = true
                    lastError = .recoveryCleanupRequired(URL(fileURLWithPath: pending.documentID))
                    continue
                }
                continue
            }
            guard await replayRecoveryAction(pending) else {
                failed = true
                lastError = .recoveryCleanupRequired(URL(fileURLWithPath: pending.documentID))
                continue
            }
            completePendingRecovery(pending)
        }
        if !failed, pendingRecoveryCleanupActions.isEmpty {
            clearLastError(ifUnchangedSince: errorRevisionAtStart)
        }
    }

    private func advanceSaveAsRecoveryRetry(
        _ action: PendingRecoveryCleanupAction,
        continuation: SaveAsRecoveryContinuation
    ) async -> Bool {
        if continuation.phase == .retireSource {
            guard await replayRecoveryAction(action) else { return false }
            completePendingRecovery(action)
            return await retireFormerSaveAsSource(continuation.source, replacing: continuation.replacement)
        }
        // A pending draft is persisted below from the latest live source.
        // An earlier interrupted retry may already have secured that draft.
        // Replaying its stale generation first would block all later retries.
        if action.kind != .publishSession, action.kind != .persist {
            guard await replayRecoveryAction(action) else { return false }
        }
        guard let replacement = await prepareSaveAsRecoveryContinuation(continuation, action: action) else {
            return false
        }
        let publicationAction = PendingRecoveryCleanupAction.publishSession(for: replacement)
        let publishedContinuation = continuation
            .withReplacement(replacement)
            .withPhase(.sessionPublished)
        completePendingRecovery(action)
        registerPendingRecovery(publicationAction, continuation: publishedContinuation)
        guard await replayRecoveryAction(publicationAction) else { return false }
        guard await acknowledgePublishedSaveAsRecovery(publishedContinuation) else { return false }
        // Retirement records its own retry. Once the redirect has been
        // acknowledged, never replay publication against the removed link.
        completePendingRecovery(publicationAction)
        return await retireFormerSaveAsSource(continuation.source, replacing: replacement)
    }

    private func replayRecoveryAction(_ pending: PendingRecoveryCleanupAction) async -> Bool {
        switch pending.kind {
        case .remove:
            return await tabStore.recoveryBuffer
                .removeWithOutcome(for: pending.documentID, epoch: pending.epoch).isAbsent
        case .retire:
            return await tabStore.recoveryBuffer
                .retireWithOutcome(for: pending.documentID, epoch: pending.epoch).isAbsent
        case .persist:
            guard let recoveryBuffer = pending.recoveryBuffer else { return false }
            do {
                return try await recoveryBuffer.saveCurrentLifetime(
                    content: pending.text,
                    for: pending.documentID,
                    version: pending.mutationGeneration,
                    epoch: pending.epoch
                )
            } catch {
                return false
            }
        case .migrate:
            guard let sourceDocumentID = pending.sourceDocumentID,
                  let sourceEpoch = pending.sourceEpoch,
                  let recoveryBuffer = pending.recoveryBuffer else { return false }
            return await recoveryBuffer.migrateWithOutcome(
                from: sourceDocumentID,
                to: pending.documentID,
                content: pending.text,
                version: pending.mutationGeneration,
                sourceEpoch: sourceEpoch,
                destinationEpoch: pending.epoch
            ).isComplete
        case .acknowledgeMigration:
            guard let sourceDocumentID = pending.sourceDocumentID,
                  let sourceEpoch = pending.sourceEpoch,
                  let recoveryBuffer = pending.recoveryBuffer else { return false }
            return await recoveryBuffer.acknowledgeMigration(
                from: sourceDocumentID,
                sourceEpoch: sourceEpoch,
                to: pending.documentID,
                destinationEpoch: pending.epoch
            ).isAbsent
        case .publishSession:
            return await publishSaveAsSession()
        }
    }

    private func prepareSaveAsRecoveryContinuation(
        _ continuation: SaveAsRecoveryContinuation, action: PendingRecoveryCleanupAction
    ) async -> FileDocument? {
        // The owning tab, active or not: a retry must not stay stuck until the user happens to activate that tab.
        guard let tab = tabStore.tabs.first(where: {
            isSameDocumentLifetime($0.document, continuation.source)
                || isSameDocumentLifetime($0.document, continuation.replacement)
        }) else { return nil }
        let current = tab.document
        let replacement: FileDocument = if !isSameDocumentLifetime(current, continuation.source) {
            current
        } else if isCurrent(continuation.source, inTab: tab.id) {
            continuation.replacement
        } else if continuation.source.id == continuation.replacement.id {
            current.rebindingSavedDestination(
                from: continuation.replacement, publishedText: continuation.source.text
            )
        } else {
            current.rebindingSavedDestination(from: continuation.replacement)
        }
        guard await recoverySnapshotIsDurable(
            for: replacement, from: continuation.source, staged: continuation.replacement
        ) else {
            // The file write and the ownership handoff can fail separately.
            // Keep a verified newer staged snapshot across multiple attempts.
            if isSameDocumentLifetime(current, continuation.source),
               await (try? replacement.recoveryBuffer.hasStagedSuccessor(
                   replacement, replacing: continuation.source
               )) == true {
                retainRetrySnapshot(replacement, for: current, action: action, continuation: continuation)
            }
            return nil
        }
        await afterRecoveryRetryPersistence?()
        // Durability was awaited: if the live document changed meanwhile, publishing `replacement` would overwrite it.
        guard isCurrent(current, inTab: tab.id) else {
            // The destination generation just persisted can be ahead of the
            // still-open source. Rebase another retry on that durable version
            // so a fresh edit never reuses its sequence number.
            retainRetrySnapshot(replacement, for: current, action: action, continuation: continuation)
            return nil
        }
        tabStore.updateDocument(inTab: tab.id) { _ in replacement }
        return replacement
    }

    private func retainRetrySnapshot(
        _ replacement: FileDocument, for current: FileDocument,
        action: PendingRecoveryCleanupAction, continuation: SaveAsRecoveryContinuation
    ) {
        guard isSameDocumentLifetime(current, continuation.source),
              documentLifetimeIsOpen(with: current),
              pendingRecoveryCleanupActions.contains(where: { $0 == action && $0.hasSamePayload(as: action) })
        else { return }
        completePendingRecovery(action)
        registerPendingRecovery(
            .persist(for: replacement), continuation: continuation.withReplacement(replacement)
        )
    }

    private func acknowledgePublishedSaveAsRecovery(
        _ continuation: SaveAsRecoveryContinuation
    ) async -> Bool {
        let replacement = continuation.replacement
        let needsAcknowledgement = continuation.phase != .retireSource
            && (continuation.source.id != replacement.id
                || continuation.source.recoveryEpoch != replacement.recoveryEpoch)
        if needsAcknowledgement {
            let acknowledgement = await replacement.recoveryBuffer.acknowledgeMigration(
                from: continuation.source.id,
                sourceEpoch: continuation.source.recoveryEpoch,
                to: replacement.id,
                destinationEpoch: replacement.recoveryEpoch
            )
            guard acknowledgement.isAbsent else {
                lastError = recoveryCleanupError(acknowledgement, document: continuation.source)
                return false
            }
        }
        return true
    }

    func enqueueSaveAsRetry(
        _ action: PendingRecoveryCleanupAction,
        source: FileDocument,
        replacement: FileDocument,
        context: SaveContext,
        phase: SaveAsRecoveryRetryPhase
    ) {
        registerPendingRecovery(
            action,
            continuation: SaveAsRecoveryContinuation(
                source: source,
                replacement: replacement,
                context: context,
                phase: phase
            )
        )
    }

    /// Registers `action`, REPLACING any registration with the same identity
    /// (a newer failure for the same lifetime carries the newer payload;
    /// `Set.insert` would have silently kept the older one) and its
    /// continuation (#183 F01).
    func registerPendingRecovery(
        _ action: PendingRecoveryCleanupAction,
        continuation: SaveAsRecoveryContinuation? = nil
    ) {
        pendingRecoveryCleanupActions.remove(action)
        pendingRecoveryCleanupActions.insert(action)
        pendingSaveAsRecoveryContinuations.removeValue(forKey: action)
        if let continuation {
            pendingSaveAsRecoveryContinuations[action] = continuation
        }
    }

    /// Clears `action` once it has been replayed — but only if the registration
    /// still holds the payload that was replayed. A newer failure registered
    /// while the replay was awaiting must stay pending.
    func completePendingRecovery(_ action: PendingRecoveryCleanupAction) {
        guard let registered = pendingRecoveryCleanupActions.first(where: { $0 == action }),
              registered.hasSamePayload(as: action) else { return }
        pendingRecoveryCleanupActions.remove(action)
        pendingSaveAsRecoveryContinuations.removeValue(forKey: action)
    }
}
