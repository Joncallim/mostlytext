import FileCore
import Foundation
import Workspace

extension ExternalFileController {
    /// One owner from mint through recovery. The watcher and a conflict command
    /// can discover the same move in adjacent main-actor turns.
    @discardableResult
    func applyMove(_ snapshot: FileSnapshot, to document: FileDocument,
                   model: WorkspaceModel) async -> OperationContext? {
        let context = OperationContext(document: document, generation: lifecycleGeneration)
        guard !disposed, preparingMoveGeneration != context.generation, isCurrent(context, in: model) else {
            return nil
        }
        // A different recovery action may have superseded an earlier failed retry.
        if pendingMove != nil {
            guard recoveryRetryAction.map(matchesPendingMoveRetry) != true else { return nil }
            pendingMove = nil
        }
        consumeDeferredMoveRead()
        let url = snapshot.revision.url
        guard !destinationIsOpen(url) else {
            applyUnavailable(.moveCollidesWithOpenDocument, to: document, model: model)
            return nil
        }

        preparingMoveGeneration = context.generation
        defer { endMovePreparation(context.generation) }
        guard await model.finishPriorPublication(for: document), model.canChangeFileIdentity,
              isCurrent(context, in: model), !disposed else {
            // The file can move while another Save As is still waiting
            // for the session. Re-read it once that owner has finished.
            deferMoveObservation(context, in: model)
            return nil
        }
        let rebound: FileDocument
        do {
            rebound = try await document.renamed(to: url, preparedBy: document.recoveryBuffer)
        } catch {
            guard isCurrent(context, in: model) else { return nil }
            applyUnavailable(.readFailed("Unable to prepare recovery for the moved file."), to: document, model: model)
            return nil
        }
        guard isCurrent(context, in: model) else { return nil }
        let replacement = rebound.reconcilingExternalSnapshot(snapshot).document
        let move = PendingMove(context: context, source: document, replacement: replacement, snapshot: snapshot)
        pendingMove = move
        guard await prepareMoveRecovery(from: document, to: replacement) else { return nil }
        await onInitialMoveRecoveryPrepared?()
        return await finishPreparedMove(move)
    }

    private func deferMoveObservation(_ context: OperationContext, in model: WorkspaceModel) {
        guard !disposed, let url = context.fileURL, isBindingCurrent(generation: context.generation, url: url)
        else { return }
        deferredMoveGeneration = context.generation
        refreshDeferredMove(in: model)
    }

    func refreshDeferredMove(in model: WorkspaceModel) {
        guard let generation = deferredMoveGeneration, model.canChangeFileIdentity else { return }
        deferredMoveGeneration = nil
        guard !disposed, generation == lifecycleGeneration, let url = boundURL,
              model.activeDocument?.fileURL?.standardizedFileURL == url else { return }
        // Dispatch is not delivery. A successful Quit must still wait for
        // the matching observation, including while the read is debounced.
        awaitingMoveReadGeneration = generation
        Task { [monitor] in
            await monitor.requestRefresh(expectedURL: url, bindingToken: generation)
        }
    }

    func consumeDeferredMoveRead() {
        if deferredMoveGeneration != nil {
            deferredMoveGeneration = nil
        }
        awaitingMoveReadGeneration = nil
    }

    var awaitsObservedMoveRead: Bool {
        !disposed && ownsActiveTab && (deferredMoveGeneration == lifecycleGeneration
            || awaitingMoveReadGeneration == lifecycleGeneration)
    }

    /// Only a matching, recoverable failure may keep the move reserved between attempts.
    private func endMovePreparation(_ generation: UInt) {
        guard preparingMoveGeneration == generation else { return }
        preparingMoveGeneration = nil
        if pendingMove?.context.generation == generation,
           recoveryRetryAction.map(matchesPendingMoveRetry) != true {
            pendingMove = nil
        }
    }

    func discardMoveRetry() {
        if let retry = recoveryRetryAction, matchesPendingMoveRetry(retry) {
            recoveryRetryAction = nil
            if case .recoveryCleanup = notice {
                notice = .none
            }
        }
        pendingMove = nil
    }

    /// A failed rename is obsolete if the source is readable again. A failed
    /// migration can already have removed its original recovery file. Rebase
    /// that draft before asking for a fresh observation on the same binding.
    func recoverReturnedSourceIfNeeded(_ url: URL, in model: WorkspaceModel) async -> Bool {
        guard let move = pendingMove, ownsPendingMove(move, in: model),
              preparingMoveGeneration != lifecycleGeneration else { return false }
        discardMoveRetry()
        guard move.replacement.state == .dirty || move.replacement.state == .conflict else { return false }
        let generation = lifecycleGeneration
        preparingMoveGeneration = generation
        defer { endMovePreparation(generation) }
        await preserveCurrentDocumentAfterStaleInitialMove(in: model, reversing: move)
        if isBindingCurrent(generation: generation, url: url.standardizedFileURL) {
            await monitor.requestRefresh(expectedURL: url, bindingToken: generation)
        }
        return true
    }

    /// A Finder move has already changed the disk path when we learn about it.
    /// Until this binding adopts the new identity, Quit cannot promise to reopen it.
    var isPreparingObservedMove: Bool {
        !disposed && ownsActiveTab && preparingMoveGeneration == lifecycleGeneration
    }

    /// Remember only the destination lifetime. The retry itself stays on the
    /// controller and must still match the live source when the user responds.
    var pendingMoveRetryEpoch: UUID? {
        guard ownsActiveTab, let model, let move = pendingMove, ownsPendingMove(move, in: model),
              let recoveryRetryAction, matchesPendingMoveRetry(recoveryRetryAction) else { return nil }
        return move.replacement.recoveryEpoch
    }

    private func destinationIsOpen(_ url: URL) -> Bool {
        guard let coordinator, let owner else { return false }
        return coordinator.controllerForDocument(url: url, excluding: owner) != nil
    }

    private func ownsPendingMove(_ move: PendingMove, in model: WorkspaceModel) -> Bool {
        !disposed && pendingMove?.replacement.recoveryEpoch == move.replacement.recoveryEpoch
            && lifecycleGeneration == move.context.generation
            && model.activeDocument?.id == move.source.id
            && model.activeDocument?.recoveryEpoch == move.source.recoveryEpoch
    }

    /// Recheck the draft on the serialized recovery queue. If the user has
    /// edited, preserve that draft even when the first attempt partly succeeded.
    func retryMove(_ move: PendingMove) async {
        guard let model, ownsPendingMove(move, in: model),
              let action = recoveryRetryAction, matchesPendingMoveRetry(action) else { return }
        guard preparingMoveGeneration != move.context.generation else { return }
        preparingMoveGeneration = move.context.generation
        defer { endMovePreparation(move.context.generation) }
        guard await verifyMoveDestination(move, in: model) else { return }
        guard isCurrent(move.context, in: model) else {
            discardMoveRetry()
            await abandonStaleMoveRetry(move)
            return
        }
        guard await prepareMoveRecovery(from: move.source, to: move.replacement) else { return }
        _ = await finishPreparedMove(move)
    }

    /// Finder can move the same file twice while a recovery action is
    /// suspended. Never rebind a tab to a different writer at the first name.
    private func verifyMoveDestination(_ move: PendingMove, in model: WorkspaceModel) async -> Bool {
        let expected = move.snapshot.revision
        let store = move.source.fileStore
        let actual = await Task.detached(priority: .userInitiated) {
            try? store.readRevision(from: expected.url)
        }.value
        guard ownsPendingMove(move, in: model) else { return false }
        guard actual == expected else {
            discardMoveRetry()
            // A dirty migration can already have retired the source draft.
            // Rebase that lifetime before looking for its new destination.
            if move.replacement.state == .dirty || move.replacement.state == .conflict {
                await abandonStaleMoveRetry(move)
            } else {
                // A clean preparation removed recovery at the proposed
                // version. The next missing-file draft must outrank it.
                model.tabStore.updateActiveDocument {
                    $0.advancingRecoveryVersion(after: move.replacement.mutationGeneration)
                }
            }
            deferMoveObservation(move.context, in: model)
            return false
        }
        return true
    }

    private func finishPreparedMove(_ move: PendingMove) async -> OperationContext? {
        guard let model, ownsPendingMove(move, in: model),
              await verifyMoveDestination(move, in: model) else { return nil }
        let collision = destinationIsOpen(move.snapshot.revision.url)
        guard !collision, isCurrent(move.context, in: model) else {
            await preserveCurrentDocumentAfterStaleInitialMove(in: model, reversing: move)
            if collision, lifecycleGeneration == move.context.generation,
               let current = model.activeDocument, current.id == move.source.id {
                applyUnavailable(.moveCollidesWithOpenDocument, to: current, model: model)
            }
            return nil
        }
        pendingMove = nil
        let rollback = moveRollback
        moveRollback = nil
        let replacement = replacementForMove(move)
        let snapshot = move.snapshot
        model.tabStore.updateActiveDocument { _ in replacement }
        synchronize(with: replacement)
        let accepted = OperationContext(document: replacement, generation: lifecycleGeneration)
        coordinator?.remapFolderRootsAfterAcceptedMove(
            from: move.source.fileURL ?? snapshot.revision.url,
            to: snapshot.revision.url
        )

        if !replacement.text.isExactlyEqual(to: move.source.text) {
            replaceEditorText(with: replacement.text)
        }
        if replacement.state == .conflict {
            latestExternalSnapshot = snapshot
            noticeTask?.cancel()
            notice = .conflict
        } else {
            latestExternalSnapshot = nil
            showTransient(.moved(snapshot.revision.url))
        }

        afterMovePublication?()
        // Publish the accepted identity before clearing its migration redirect.
        // If the session write fails, retaining the redirect remains the safe
        // crash-recovery outcome.
        if await model.tabStore.publishRenameSession(),
           !disposed, model.activeDocument?.id == replacement.id,
           model.activeDocument?.recoveryEpoch == replacement.recoveryEpoch {
            _ = await move.source.recoveryBuffer.acknowledgeMigration(
                from: move.source.id,
                sourceEpoch: move.source.recoveryEpoch,
                to: replacement.id,
                destinationEpoch: replacement.recoveryEpoch
            )
            if let rollback {
                await finishCleanRollback(rollback, after: move)
            }
        }
        coordinator?.scheduleSaveSession()
        return accepted
    }

    /// A refusal leaves only identity information. The next attempt must
    /// read the live draft instead of replaying a captured block of text.
    struct MoveRollback: Equatable {
        let id: String
        let source: UUID
        let unusedID: String
        let unused: UUID
        let owner: UUID
        let generation: UInt

        func matches(_ link: RecoveryMigration) -> Bool {
            link.sourceDocumentID == id && link.sourceEpoch == source.uuidString.lowercased()
                && link.destinationDocumentID == unusedID && link.destinationEpoch == unused.uuidString.lowercased()
        }
    }

    func reserveMoveRollback(_ move: PendingMove, to preserved: FileDocument) {
        guard preserved.id == move.source.id, preserved.recoveryEpoch != move.source.recoveryEpoch,
              move.replacement.state != .clean, lifecycleGeneration == move.context.generation else { return }
        moveRollback = MoveRollback(
            id: move.source.id, source: move.source.recoveryEpoch, unusedID: move.replacement.id,
            unused: move.replacement.recoveryEpoch, owner: preserved.recoveryEpoch, generation: move.context.generation
        )
    }

    private func rollbackOwner(_ rollback: MoveRollback, in model: WorkspaceModel) -> FileDocument? {
        guard !disposed, ownsActiveTab, lifecycleGeneration == rollback.generation,
              moveRollback == rollback, let current = model.activeDocument,
              current.id == rollback.id, current.recoveryEpoch == rollback.owner else { return nil }
        return current
    }

    /// A saved session can still name A after its draft was moved to B.
    /// Roll that exact copy back to the protected A. A crash before
    /// publication follows A → B → A′. Never touch another opening of B.
    func finishMoveRollback(in model: WorkspaceModel) async {
        guard let rollback = moveRollback else { return }
        guard let buffer = rollbackOwner(rollback, in: model)?.recoveryBuffer else {
            moveRollback = nil
            return
        }
        guard let links = try? await buffer.pendingMigrations(),
              let latest = rollbackOwner(rollback, in: model) else { return }
        guard links.contains(where: rollback.matches) else {
            moveRollback = nil
            return
        }
        guard latest.state != .clean,
              await recoveryExecutor.migrate(
                  buffer, oldID: rollback.unusedID, sourceEpoch: rollback.unused, document: latest
              ).isComplete,
              rollbackOwner(rollback, in: model) != nil else { return }
        moveRollback = nil
        guard await model.tabStore.publishRenameSession(), !disposed, ownsActiveTab,
              lifecycleGeneration == rollback.generation, model.activeDocument?.recoveryEpoch == rollback.owner,
              await buffer.acknowledgeMigration(
                  from: rollback.id, sourceEpoch: rollback.source, to: rollback.unusedID,
                  destinationEpoch: rollback.unused
              ).isAbsent else { return }
        await buffer.acknowledgeMigration(
            from: rollback.unusedID, sourceEpoch: rollback.unused, to: rollback.id, destinationEpoch: rollback.owner
        )
    }

    /// Settle the previous recovery first. A further refusal belongs
    /// to the new observation's normal, owner-bound Retry action.
    func finishRollbackBeforeMoving(
        _ move: PendingMove, retry action: RecoveryAction, in model: WorkspaceModel
    ) async -> Bool {
        // A clean source can move directly. Keep the old draft until
        // publication above verifies the new path.
        if move.source.state == .clean, move.replacement.state == .clean {
            return true
        }
        await finishMoveRollback(in: model)
        guard ownsPendingMove(move, in: model) else { return false }
        if moveRollback == nil, isCurrent(move.context, in: model) {
            return true
        }
        let location = await move.source.recoveryBuffer.recoveryLocation(
            for: move.source.id, epoch: move.source.recoveryEpoch
        )
        guard ownsPendingMove(move, in: model) else { return false }
        recoveryRetryAction = action
        noticeTask?.cancel()
        notice = .recoveryCleanup(location)
        return false
    }

    /// A returned source can already match the draft. Do not write the
    /// old text back. Release only our abandoned copy after the clean
    /// destination has been accepted and its session verified.
    private func finishCleanRollback(_ rollback: MoveRollback, after move: PendingMove) async {
        let buffer = move.source.recoveryBuffer
        guard move.source.state == .clean, move.replacement.state == .clean,
              rollback.generation == move.context.generation, rollback.id == move.source.id,
              rollback.owner == move.source.recoveryEpoch,
              let links = try? await buffer.pendingMigrations(), links.contains(where: rollback.matches),
              await buffer.acknowledgeMigration(
                  from: rollback.id, sourceEpoch: rollback.source,
                  to: rollback.unusedID, destinationEpoch: rollback.unused
              ).isAbsent else { return }
        await buffer.retireWithOutcome(for: rollback.unusedID, epoch: rollback.unused)
    }

    func matchesPendingMoveRetry(_ action: RecoveryAction) -> Bool {
        guard let pendingMove else { return false }
        switch action {
        case let .migrate(_, oldID, sourceEpoch, document, ownerID, ownerEpoch, generation):
            return oldID == pendingMove.source.id
                && sourceEpoch == pendingMove.source.recoveryEpoch
                && document.id == pendingMove.replacement.id
                && document.recoveryEpoch == pendingMove.replacement.recoveryEpoch
                && ownerID == pendingMove.source.id
                && ownerEpoch == pendingMove.source.recoveryEpoch
                && generation == pendingMove.context.generation
        case let .remove(_, id, version, epoch, generation):
            return id == pendingMove.source.id
                && version == pendingMove.replacement.mutationGeneration
                && epoch == pendingMove.source.recoveryEpoch
                && generation == pendingMove.context.generation
        case .persist, .retire:
            return false
        }
    }
}
