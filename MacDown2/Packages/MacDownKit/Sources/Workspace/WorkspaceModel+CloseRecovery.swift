import FileCore
import Foundation

@MainActor
extension WorkspaceModel {
    /// A close path retired `document`'s recovery lifetime, but the document was edited during the retire and stays
    /// open. That lifetime now rejects every recovery write, so move the live document to a fresh one. The renewal is
    /// rebased onto the LIVE document in its original tab and published before it is persisted: text typed during
    /// either await is kept, and switching tabs cannot leave that document on a retired recovery lifetime.
    public func renewRecoveryLifetime(retiredFrom document: FileDocument) async {
        guard let tabID = tabRetainingLifetime(of: document)?.id,
              let epoch = try? await document.recoveryBuffer.mintRecoveryEpoch(),
              let live = tabStore.tabs.first(where: { $0.id == tabID })?.document,
              live.id == document.id, live.recoveryEpoch == document.recoveryEpoch else { return }
        let replacement = live.withReplacementRecoveryLifetime(epoch)
        tabStore.updateDocument(inTab: tabID) { _ in replacement }
        // A clean document has nothing to recover; a record for it would never be removed and a relaunch after the
        // file changed would restore it as a false conflict.
        if replacement.state != .clean {
            _ = await replacement.persistRecovery()
        }
    }

    /// After a close attempt: retire the closing document's recovery unless its tab is still open on the same
    /// lifetime (a failed Save-and-close keeps the unsaved tab and its recovery).
    func retireRecoveryIfClosed(_ closingDocument: FileDocument, tabID: UUID?) async {
        let retained = tabStore.tabs.first { $0.id == tabID }
            .map { isSameDocumentLifetime($0.document, closingDocument) }
        guard retained != true else { return }
        let cleanup = await closingDocument.recoveryBuffer.retireWithOutcome(
            for: closingDocument.id,
            epoch: closingDocument.recoveryEpoch
        )
        if !cleanup.isAbsent {
            registerPendingRecovery(.retire(for: closingDocument))
            lastError = recoveryCleanupError(cleanup)
        }
    }

    /// Keep cleanup for the original key separate from edits on the tab
    /// that had to remain open. Retry must never discard those newer edits.
    public func keepOpenAfterFailedRetirement(_ document: FileDocument, outcome: RecoveryCleanupResult) async {
        guard !outcome.isAbsent else { return }
        let pending = PendingRecoveryCleanupAction.retire(for: document)
        registerPendingRecovery(pending)
        lastError = recoveryCleanupError(outcome)
        if await document.recoveryBuffer.isRetired(for: document.id, epoch: document.recoveryEpoch),
           tabRetainingLifetime(of: document) != nil {
            // A competing owner may delay registration of the successor.
            // A plain cleanup must not leave this tab on a fenced lifetime.
            let reservation = PendingRecoveryCleanupAction.reserveClose(for: document)
            completePendingRecovery(pending)
            registerPendingRecovery(reservation)
            _ = await retainRenewedTab(document, pending: reservation)
        } else {
            await preserveOpenDocumentAfterFailedCloseRetirement(document)
        }
    }

    /// A failed retirement may have written the durable stale-write fence before its cleanup marker failed. Keep the
    /// tab open on a new managed lifetime so future edits and relaunch recovery never depend on that ambiguous one.
    /// Like `renewRecoveryLifetime`, the new lifetime is rebased onto the LIVE document and published before it is
    /// persisted, so text typed during either await is kept rather than replaced by an older copy. A tab switch
    /// while the recovery actor runs does not change which open document needs the new lifetime.
    func preserveOpenDocumentAfterFailedCloseRetirement(_ document: FileDocument) async {
        guard let tabID = tabRetainingLifetime(of: document)?.id,
              let epoch = try? await document.recoveryBuffer.mintRecoveryEpoch(),
              let live = tabStore.tabs.first(where: { $0.id == tabID })?.document,
              live.id == document.id,
              live.recoveryEpoch == document.recoveryEpoch else { return }
        let replacement = live.withReplacementRecoveryLifetime(epoch)
        tabStore.updateDocument(inTab: tabID) { _ in replacement }
        // A clean document has nothing to recover; a record for it would never be removed and a relaunch after the
        // file changed would restore it as a false conflict.
        if replacement.state != .clean {
            _ = await replacement.persistRecovery()
        }
    }

    private func tabRetainingLifetime(of document: FileDocument) -> WorkspaceTab? {
        tabStore.tabs.first {
            $0.document.id == document.id && $0.document.recoveryEpoch == document.recoveryEpoch
        }
    }

    /// This path owns the old cleanup while the live editor owns the new
    /// key. Do not let a later edit change the identity targeted by Retry.
    private func retainRenewedTab(
        _ document: FileDocument, pending: PendingRecoveryCleanupAction
    ) async -> PendingRecoveryCleanupAction? {
        // An in-flight writer still owns this exact lifetime, even on a
        // background tab. Let it adopt its baseline or report its failure
        // before moving the latest edits to a different recovery key.
        guard let tabID = tabRetainingLifetime(of: document)?.id, !isSaving(document),
              let epoch = try? await document.recoveryBuffer.reserveCloseSuccessor(of: document) else { return nil }
        guard let live = tabStore.tabs.first(where: { $0.id == tabID })?.document,
              isSameDocumentLifetime(live, document), live.recoveryBuffer === document.recoveryBuffer,
              pendingRecoveryCleanupActions.contains(pending), !isSaving(live) else {
            await document.recoveryBuffer.cancelCloseReservation(epoch, for: document)
            return nil
        }
        let replacement = live.withReplacementRecoveryLifetime(epoch)
        let action = PendingRecoveryCleanupAction.renewedClose(source: document, destination: replacement)
        completePendingRecovery(pending)
        registerPendingRecovery(action)
        tabStore.updateDocument(inTab: tabID) { _ in replacement }
        if replacement.state != .clean {
            _ = await replacement.persistRecovery()
        }
        return action
    }

    func retryCloseReservation(_ pending: PendingRecoveryCleanupAction) async throws(WorkspaceError) -> UUID {
        guard let live = retainedDestination(pending),
              let action = await retainRenewedTab(live, pending: pending) else { throw .recoveryCleanupRequired(nil) }
        try await finishRenewedClose(action)
        completePendingRecovery(action)
        return action.epoch
    }

    /// Reuse the same publisher as Save As. A native window's temporary
    /// tab store cannot acknowledge a change to the coordinator's session.
    func finishRenewedClose(_ pending: PendingRecoveryCleanupAction) async throws(WorkspaceError) {
        guard let old = pending.sourceEpoch, let buffer = pending.recoveryBuffer,
              pending.sourceDocumentID?.utf8.elementsEqual(pending.documentID.utf8) == true,
              let document = retainedDestination(pending) else { throw .recoveryCleanupRequired(nil) }
        if document.state != .clean, await !document.persistRecovery() {
            throw .recoveryCleanupRequired(nil)
        }
        try await settleOverlappingSave(for: document, renewal: pending)
        let published = if let saveAsSessionPublisher {
            await saveAsSessionPublisher()
        } else {
            await tabStore.saveSession(verifyingPublication: true)
        }
        guard published, retainedDestination(pending) != nil else { throw .recoveryCleanupRequired(nil) }
        let cleanup = await buffer.retireWithOutcome(for: pending.documentID, epoch: old)
        guard cleanup.isAbsent else { throw recoveryCleanupError(cleanup) }
        try await replayMigration(pending)
    }

    func isInPlaceSaveRetry(_ action: PendingRecoveryCleanupAction) -> Bool {
        (action.kind == .remove || action.kind == .persist) && pendingSaveAsRecoveryContinuations[action] == nil
    }

    /// A save followed by typing can leave either a failed removal or a
    /// failed persist for this same key. By now a dirty live revision is
    /// durable, so do not replay an older write or rotate the published key.
    private func settleOverlappingSave(
        for document: FileDocument, renewal: PendingRecoveryCleanupAction
    ) async throws(WorkspaceError) {
        let actions = pendingRecoveryCleanupActions.filter { isInPlaceSaveRetry($0) && renewal.ownsSaveRetry($0) }
        guard !actions.isEmpty else { return }
        guard actions.allSatisfy({ action in
            action.mutationGeneration < document.mutationGeneration || (action.matches(document)
                && (action.kind == .persist) == (document.state != .clean))
        }) else { throw .recoveryCleanupRequired(nil) }
        if document.state == .clean {
            let outcome = await document.recoveryBuffer.removeWithOutcome(
                for: document.id, version: document.mutationGeneration, epoch: document.recoveryEpoch
            )
            guard outcome.isAbsent else { throw recoveryCleanupError(outcome) }
        }
        for action in actions {
            completePendingRecovery(action)
        }
    }

    private func retainedDestination(_ pending: PendingRecoveryCleanupAction) -> FileDocument? {
        tabStore.tabs.first {
            $0.document.recoveryEpoch == pending.epoch && $0.document.recoveryBuffer === pending.recoveryBuffer
                && $0.document.id.utf8.elementsEqual(pending.documentID.utf8)
        }?.document
    }
}
