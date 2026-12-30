import FileCore
import Foundation

@MainActor
extension WorkspaceModel {
    /// Replays only the exact lifetime whose post-publication cleanup failed.
    /// It can never retire a later Save As descendant by pathname alone.
    public func retryRecoveryCleanup() async {
        _ = await retryRecoveryCleanup(trackingCloseOf: nil)
    }

    /// Only a completed reservation for this exact document can hand a
    /// picker its successor. A later active tab is never evidence of one.
    func retryRecoveryCleanup(trackingCloseOf document: FileDocument?) async -> UUID? {
        guard !isReplayingRecovery else { return nil }
        var replacement: UUID?
        isReplayingRecovery = true
        defer { isReplayingRecovery = false }
        let revision = errorRevision
        let pendingActions = pendingRecoveryCleanupActions
        for pending in pendingActions {
            // The renewal owns the in-place save's retry until its edit
            // has been secured. Set order must not decide which write wins.
            if deferredToSaveAs(pending) || (isInPlaceSaveRetry(pending) &&
                pendingActions.contains(where: { $0.ownsSaveRetry(pending) })) {
                continue
            }
            guard await preserveEditedCleanupDocument(for: pending, since: revision) else { continue }
            // A newer failure may have replaced the payload of this identity.
            guard let current = pendingRecoveryCleanupActions.first(where: { $0 == pending }) else { continue }
            do {
                if let continuation = pendingSaveAsRecoveryContinuations[current] {
                    try await advanceSaveAsRecoveryRetry(current, continuation: continuation, revision: revision)
                } else {
                    if let epoch = try await replayRecoveryAction(current), let document,
                       current.epoch == document.recoveryEpoch, current.recoveryBuffer === document.recoveryBuffer,
                       current.documentID.utf8.elementsEqual(document.id.utf8) {
                        replacement = epoch
                    }
                    completePendingRecovery(current)
                }
            } catch {
                // A retry can finish after a newer failure or dismissal.
                // Never turn a document ID into a file path for Finder.
                if errorRevision == revision {
                    lastError = error
                }
            }
        }
        if pendingRecoveryCleanupActions.isEmpty {
            clearLastError(ifUnchangedSince: revision)
        }
        return replacement
    }

    func advanceSaveAsRecoveryRetry(
        _ action: PendingRecoveryCleanupAction,
        continuation: SaveAsRecoveryContinuation,
        revision: UInt64
    ) async throws(WorkspaceError) {
        if continuation.phase == .retireSource {
            try await replayRecoveryAction(action)
            completePendingRecovery(action)
            _ = await retireFormerSaveAsSource(
                continuation.source, replacing: continuation.replacement, retryRevision: revision
            )
            return
        }
        // A pending draft is persisted below from the latest live source.
        // An earlier interrupted retry may already have secured that draft.
        // Replaying its stale generation first would block all later retries.
        if action.kind != .publishSession, action.kind != .persist {
            try await replayRecoveryAction(action)
        }
        guard let replacement = await prepareSaveAsRecoveryContinuation(continuation, action: action) else {
            throw .recoveryCleanupRequired(nil)
        }
        guard stillOwnsRetry(action, continuation) else { throw .recoveryCleanupRequired(nil) }
        let publicationAction = PendingRecoveryCleanupAction.publishSession(for: replacement)
        let publishedContinuation = continuation
            .withReplacement(replacement)
            .withPhase(.sessionPublished)
        completePendingRecovery(action)
        registerPendingRecovery(publicationAction, continuation: publishedContinuation)
        try await replayRecoveryAction(publicationAction)
        guard stillOwnsRetry(publicationAction, publishedContinuation),
              documentLifetimeIsOpen(with: replacement) else { throw .recoveryCleanupRequired(nil) }
        try await acknowledgePublishedSaveAsRecovery(publishedContinuation)
        // Retirement records its own retry. Once the redirect has been
        // acknowledged, never replay publication against the removed link.
        completePendingRecovery(publicationAction)
        _ = await retireFormerSaveAsSource(continuation.source, replacing: replacement, retryRevision: revision)
    }

    @discardableResult
    private func replayRecoveryAction(_ pending: PendingRecoveryCleanupAction) async throws(WorkspaceError) -> UUID? {
        switch pending.kind {
        case .remove, .retire:
            let outcome = if pending.kind == .remove {
                // Retry the same versioned removal. A late autosave from
                // before this save must not recreate the retired draft.
                await (pending.recoveryBuffer ?? tabStore.recoveryBuffer).removeWithOutcome(
                    for: pending.documentID, version: pending.mutationGeneration, epoch: pending.epoch
                )
            } else {
                await (pending.recoveryBuffer ?? tabStore.recoveryBuffer).retireWithOutcome(
                    for: pending.documentID, epoch: pending.epoch
                )
            }
            if !outcome.isAbsent {
                throw recoveryCleanupError(outcome)
            }
        case .persist:
            try await replayPersistence(pending)
        case .reserveClose:
            return try await retryCloseReservation(pending)
        case .renewedClose:
            try await finishRenewedClose(pending)
        case .migrate, .acknowledgeMigration:
            try await replayMigration(pending)
        case .publishSession:
            guard await publishSaveAsSession() else { throw .recoveryCleanupRequired(nil) }
        }
        return nil
    }

    private func replayPersistence(_ pending: PendingRecoveryCleanupAction) async throws(WorkspaceError) {
        guard let recoveryBuffer = pending.recoveryBuffer else { throw .recoveryCleanupRequired(nil) }
        let saved: Bool
        do {
            saved = try await recoveryBuffer.saveCurrentLifetime(
                content: pending.text,
                for: pending.documentID,
                version: pending.mutationGeneration,
                epoch: pending.epoch
            )
        } catch let failure as RecoveryBufferError {
            throw .recoveryCleanupRequired(recoveryURL(from: failure))
        } catch {
            throw .recoveryCleanupRequired(nil)
        }
        if !saved {
            throw .recoveryCleanupRequired(nil)
        }
    }

    func replayMigration(_ pending: PendingRecoveryCleanupAction) async throws(WorkspaceError) {
        guard let sourceDocumentID = pending.sourceDocumentID,
              let sourceEpoch = pending.sourceEpoch,
              let recoveryBuffer = pending.recoveryBuffer else { throw .recoveryCleanupRequired(nil) }
        if pending.kind == .migrate {
            let outcome = await recoveryBuffer.migrateWithOutcome(
                from: sourceDocumentID,
                to: pending.documentID,
                content: pending.text,
                version: pending.mutationGeneration,
                sourceEpoch: sourceEpoch,
                destinationEpoch: pending.epoch
            )
            if !outcome.isComplete {
                throw recoveryMigrationError(outcome)
            }
        } else {
            let outcome = await recoveryBuffer.acknowledgeMigration(
                from: sourceDocumentID,
                sourceEpoch: sourceEpoch,
                to: pending.documentID,
                destinationEpoch: pending.epoch
            )
            if !outcome.isAbsent {
                throw recoveryCleanupError(outcome)
            }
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
        guard stillOwnsRetry(action, continuation) else { return nil }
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
    ) async throws(WorkspaceError) {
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
            if !acknowledgement.isAbsent {
                throw recoveryCleanupError(acknowledgement)
            }
        }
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
