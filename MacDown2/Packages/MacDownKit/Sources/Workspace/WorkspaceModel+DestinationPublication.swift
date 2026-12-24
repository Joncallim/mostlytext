import FileCore

public extension WorkspaceModel {
    /// Native sessions contain exactly one tab per window. Only include
    /// a waiting peer when that exact destination has already been adopted.
    var awaitsPublicationOfLiveDestination: Bool {
        guard tabStore.tabs.count == 1, let activeDocument, hasPendingRecoveryCleanup else { return false }
        return pendingRecoveryCleanupActions.allSatisfy { action in
            guard action.kind == .publishSession,
                  let handoff = pendingSaveAsRecoveryContinuations[action],
                  handoff.phase != .retireSource else { return false }
            return isSameDocumentLifetime(activeDocument, handoff.replacement)
                && action.matches(handoff.replacement)
        }
    }

    /// Save As can switch the live tab before its publication result
    /// has arrived. Do not let a move steal that tab in the meantime.
    var canChangeFileIdentity: Bool {
        guard let activeDocument else { return false }
        return !isReplayingRecovery && pendingPublication(for: activeDocument) == nil
            && !(isSavingActiveDocument && saveAsAdmissions[SavingDocumentLifetime(activeDocument)] != nil)
    }

    /// Finish a previous Save As while its destination still has an
    /// owner. A normal cleanup retry can rotate a changed draft's epoch.
    /// Here the next operation already owns that epoch and must keep it.
    func finishPriorPublication(for document: FileDocument) async -> Bool {
        guard !isReplayingRecovery, isCurrent(document) else { return false }
        guard let (action, handoff) = pendingPublication(for: document) else { return true }
        guard action.kind == .publishSession, isSameDocumentLifetime(document, handoff.replacement),
              stillOwnsRetry(action, handoff) else { return false }

        isReplayingRecovery = true
        defer { isReplayingRecovery = false }
        let revision = errorRevision
        do {
            // The file may have been clean when first adopted. A newer
            // edit must remain reachable even if publication fails again.
            if document.state != .clean, document.id != handoff.source.id {
                try await linkEditedDestination(document, to: handoff.source)
                guard isCurrent(document), stillOwnsRetry(action, handoff) else { return false }
            }
            try await advanceSaveAsRecoveryRetry(action, continuation: handoff, revision: revision)
        } catch {
            if errorRevision == revision {
                lastError = error
            }
            return false
        }
        if pendingRecoveryCleanupActions.isEmpty {
            clearLastError(ifUnchangedSince: revision)
        }
        return pendingPublication(for: document) == nil && isCurrent(document)
    }

    private func pendingPublication(
        for document: FileDocument
    ) -> (PendingRecoveryCleanupAction, SaveAsRecoveryContinuation)? {
        pendingSaveAsRecoveryContinuations.first { _, handoff in
            handoff.phase != .retireSource
                && (isSameDocumentLifetime(document, handoff.replacement)
                    || isSameDocumentLifetime(document, handoff.source))
        }
    }

    private func linkEditedDestination(
        _ document: FileDocument, to source: FileDocument
    ) async throws(WorkspaceError) {
        let outcome = await document.recoveryBuffer.migrateWithOutcome(
            from: source.id, to: document.id, content: document.text,
            version: document.mutationGeneration,
            sourceEpoch: source.recoveryEpoch, destinationEpoch: document.recoveryEpoch
        )
        guard outcome.isComplete else { throw recoveryMigrationError(outcome) }
    }

    /// The queue is keyed by identity. An operation that waited may
    /// no longer own the payload registered for that same identity.
    internal func stillOwnsRetry(
        _ action: PendingRecoveryCleanupAction, _ handoff: SaveAsRecoveryContinuation
    ) -> Bool {
        guard let current = pendingSaveAsRecoveryContinuations[action] else { return false }
        return current.context.generation == handoff.context.generation && current.phase == handoff.phase
            && isSameDocumentLifetime(current.source, handoff.source)
            && sameSaveAsSnapshot(current.replacement, handoff.replacement)
            && pendingRecoveryCleanupActions.contains { $0 == action && $0.hasSamePayload(as: action) }
    }
}
