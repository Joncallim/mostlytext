import FileCore
import Foundation
import Workspace

extension ExternalFileController {
    var recoveryRetryKind: RecoveryRetryKind? {
        guard let recoveryRetryAction else { return nil }
        switch recoveryRetryAction {
        case .persist:
            return .persist
        case .remove:
            return .remove
        case .migrate:
            return .migrate
        case .retire:
            return .retire
        }
    }

    func prepareMoveRecovery(from document: FileDocument, to replacement: FileDocument) async -> Bool {
        let buffer = document.recoveryBuffer
        let action: RecoveryAction
        let migrating = replacement.state == .dirty || replacement.state == .conflict
        if migrating {
            action = .migrate(
                buffer, oldID: document.id, sourceEpoch: document.recoveryEpoch,
                document: replacement, ownerID: document.id, ownerEpoch: document.recoveryEpoch, lifecycleGeneration
            )
        } else {
            action = .remove(buffer, document.id, replacement.mutationGeneration,
                             document.recoveryEpoch, lifecycleGeneration)
        }
        let context = RecoveryActionContext(
            action: action, id: document.id, epoch: document.recoveryEpoch, generation: lifecycleGeneration
        )
        if moveRollback != nil {
            guard let model, let move = pendingMove,
                  await finishRollbackBeforeMoving(move, retry: action, in: model) else { return false }
        }
        if migrating {
            return await performRecoveryMigration(
                buffer, oldID: document.id, sourceEpoch: document.recoveryEpoch, document: replacement, context: context
            ).isComplete
        }
        return await performRecoveryRemoval(
            buffer, version: replacement.mutationGeneration, context: context
        ).isAbsent
    }

    struct PendingMove {
        let context: OperationContext
        let source: FileDocument
        let replacement: FileDocument
        let snapshot: FileSnapshot
    }

    struct PendingClose {
        let documentID: String
        let epoch: UUID
        let mutationGeneration: UInt
        let lifecycleGeneration: UInt

        init(document: FileDocument, lifecycleGeneration: UInt) {
            documentID = document.id
            epoch = document.recoveryEpoch
            mutationGeneration = document.mutationGeneration
            self.lifecycleGeneration = lifecycleGeneration
        }
    }

    func resumePendingClose(after action: RecoveryAction) async {
        guard case let .retire(_, id, epoch, generation) = action,
              let pendingClose,
              pendingClose.documentID == id,
              pendingClose.epoch == epoch,
              pendingClose.lifecycleGeneration == generation,
              lifecycleGeneration == generation,
              let model,
              let current = model.activeDocument,
              current.id == id,
              current.recoveryEpoch == epoch
        else { return }
        self.pendingClose = nil
        guard !isComposing, !model.saveRequiresWindow,
              current.mutationGeneration == pendingClose.mutationGeneration else {
            await model.renewRecoveryLifetime(retiredFrom: current) { [self] replacement in
                guard !disposed, lifecycleGeneration == generation,
                      model.activeDocument?.recoveryEpoch == replacement.recoveryEpoch else { return }
                synchronize(with: replacement)
                if replacement.state != .clean {
                    await performRecoveryPersist(
                        replacement, generation: lifecycleGeneration, action: .persist(replacement, lifecycleGeneration)
                    )
                }
            }
            return
        }
        owner?.completeCloseAfterRecoveryRetry(
            documentID: pendingClose.documentID,
            recoveryEpoch: pendingClose.epoch,
            mutationGeneration: pendingClose.mutationGeneration
        )
    }

    /// The document a bind retry must (re)install: the LIVE one when it is still the captured document's file.
    static func bindRetryDocument(live: FileDocument?, captured: FileDocument, url: URL) -> FileDocument? {
        guard let live, live.id == captured.id, live.fileURL?.standardizedFileURL == url else { return nil }
        return live
    }

    func scheduleBindRetry(for document: FileDocument, generation: UInt) {
        guard let url = document.fileURL?.standardizedFileURL, bindRetryAttempt < 3 else { return }
        bindRetryAttempt += 1
        let attempt = bindRetryAttempt
        bindRetryTask?.cancel()
        bindRetryTask = Task { @MainActor [weak self] in
            do {
                guard let sleep = self?.bindRetrySleep else { return }
                try await sleep(.milliseconds(250 * (1 << (attempt - 1))))
            } catch {
                return
            }
            guard let self, isBindingCurrent(generation: generation, url: url) else { return }
            // Retry with the LIVE document (its current encoding policy and revision), not the one captured when the
            // watcher first failed: a successful Save with Encoding in the meantime changed the policy, and
            // reinstalling the old one made the monitor report the saved file undecodable (and the document dirty).
            guard let live = Self.bindRetryDocument(live: model?.activeDocument, captured: document, url: url) else {
                return
            }
            boundURL = nil
            synchronize(with: live)
        }
    }

    /// After a recovery-epoch mint await: the live document if it is still the same document on the same (retired)
    /// lifetime within this controller's lifecycle. Text typed during the await is NOT a reason to give up: the old
    /// lifetime is already retired, so giving up strands the window on it (every recovery write rejected). The new
    /// lifetime is rebased onto the live document instead, as `WorkspaceModel.renewRecoveryLifetime` does.
    private func liveDocumentOnSameLifetime(
        as document: FileDocument,
        generation: UInt,
        in model: WorkspaceModel
    ) -> FileDocument? {
        guard lifecycleGeneration == generation, let live = model.activeDocument,
              live.id == document.id, live.recoveryEpoch == document.recoveryEpoch else { return nil }
        return live
    }

    private func renewRecoveryAfterRetirement(
        _ document: FileDocument, model: WorkspaceModel, reversing move: PendingMove? = nil
    ) async {
        let generation = lifecycleGeneration
        do {
            let epoch = try await document.recoveryBuffer.mintRecoveryEpoch()
            guard let live = liveDocumentOnSameLifetime(as: document, generation: generation, in: model) else { return }
            let replacement = live.withReplacementRecoveryLifetime(epoch)

            // The old lifetime was retired by the successful retry. Make the
            // fresh lifetime current before persistence so a failed write has
            // an exact, retryable owner rather than leaving the visible
            // document attached to a retired recovery key.
            model.tabStore.updateActiveDocument { _ in replacement }
            synchronize(with: replacement)

            // Keep the move obligation through a refusal of this first
            // persist. A later Retry still owns the same renewed tab.
            if let move {
                reserveMoveRollback(move, to: replacement)
            }
            let action = RecoveryAction.persist(replacement, lifecycleGeneration)
            let replacementContext = OperationContext(document: replacement, generation: lifecycleGeneration)
            // A document that became clean during the mint (Use Disk Version, a Save) has nothing to recover; writing
            // its text would leave a stale record that a later relaunch restores as a false conflict.
            let persisted = replacement.state == .clean ? true : await recoveryExecutor.persist(replacement)
            guard persisted else {
                guard isCurrent(replacementContext, in: model) else {
                    if move != nil {
                        await finishMoveRollback(in: model)
                    }
                    return
                }
                recoveryRetryAction = action
                let location = await replacement.recoveryBuffer.recoveryLocation(
                    for: replacement.id,
                    epoch: replacement.recoveryEpoch
                )
                guard isCurrent(replacementContext, in: model) else { return }
                notice = .recoveryCleanup(location)
                return
            }
            if move != nil {
                await finishMoveRollback(in: model)
            }
            coordinator?.scheduleSaveSession()
        } catch {
            let location = await document.recoveryBuffer.recoveryLocation(
                for: document.id,
                epoch: document.recoveryEpoch
            )
            guard liveDocumentOnSameLifetime(as: document, generation: generation, in: model) != nil else { return }
            notice = .recoveryCleanup(location)
        }
    }

    /// A move recovery migration may finish just as a user edit replaces its
    /// source snapshot. The old lifetime is then retired, so preserve the
    /// currently visible text under a new managed lifetime instead of leaving
    /// the active document attached to the retired source epoch.
    func preserveCurrentDocumentAfterStaleInitialMove(
        in model: WorkspaceModel, reversing move: PendingMove? = nil
    ) async {
        pendingMove = nil
        guard let current = model.activeDocument else { return }
        await renewRecoveryAfterRetirement(current, model: model, reversing: move)
    }
}

extension ExternalFileController {
    struct CleanMoveReceipt {
        let rollback: MoveRollback
        let destination: String
        let epoch: UUID
        let buffer: RecoveryBuffer

        init?(_ rollback: MoveRollback?, after move: PendingMove) {
            guard let rollback, move.source.state == .clean, move.replacement.state == .clean,
                  rollback.generation == move.context.generation, rollback.id == move.source.id,
                  rollback.owner == move.source.recoveryEpoch else { return nil }
            self.rollback = rollback
            destination = move.replacement.id
            epoch = move.replacement.recoveryEpoch
            buffer = move.source.recoveryBuffer
        }

        /// The file returned clean. Only a verified session can release
        /// the old draft. A different owner at that name is never eligible.
        func retireUnusedCopy() async {
            guard let links = try? await buffer.pendingMigrations(), links.contains(where: rollback.matches),
                  await buffer.acknowledgeMigration(
                      from: rollback.id, sourceEpoch: rollback.source,
                      to: rollback.unusedID, destinationEpoch: rollback.unused
                  ).isAbsent else { return }
            await buffer.retireWithOutcome(for: rollback.unusedID, epoch: rollback.unused)
        }
    }

    /// The original move couldn't publish. Consume its receipt only when
    /// a later verified session contains that exact destination. Serialize
    /// cleanup with recovery Retry without suspending the session commit.
    func didPublishCleanMove(_ tab: TabSnapshot) {
        guard let receipt = unpublishedCleanMove, !disposed, ownsActiveTab,
              tab.documentID == receipt.destination, tab.documentRecoveryEpoch == receipt.epoch,
              model?.activeDocument?.recoveryEpoch == receipt.epoch else { return }
        unpublishedCleanMove = nil
        let previous = recoveryTail
        recoveryTail = Task {
            await previous?.value
            await receipt.retireUnusedCopy()
        }
    }
}
