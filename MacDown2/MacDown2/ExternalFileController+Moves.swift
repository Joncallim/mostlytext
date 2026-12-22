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
        guard !disposed, preparingMoveGeneration != context.generation, pendingMove == nil,
              isCurrent(context, in: model) else { return nil }
        let url = snapshot.revision.url
        guard !destinationIsOpen(url) else {
            applyUnavailable(.moveCollidesWithOpenDocument, to: document, model: model)
            return nil
        }

        preparingMoveGeneration = context.generation
        defer {
            if preparingMoveGeneration == context.generation {
                preparingMoveGeneration = nil
            }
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

    /// A retry is serialized with recovery writes. An edit before the retry leaves
    /// the original recovery valid. An edit during the retry may need a fresh epoch.
    func retryMove(_ move: PendingMove) async {
        guard let model, ownsPendingMove(move, in: model),
              let action = recoveryRetryAction, matchesPendingMoveRetry(action) else { return }
        guard isCurrent(move.context, in: model) else {
            pendingMove = nil
            recoveryRetryAction = nil
            await abandonStaleMoveRetry()
            return
        }
        guard await prepareMoveRecovery(from: move.source, to: move.replacement) else { return }
        _ = await finishPreparedMove(move)
    }

    private func finishPreparedMove(_ move: PendingMove) async -> OperationContext? {
        guard let model, ownsPendingMove(move, in: model) else { return nil }
        let collision = destinationIsOpen(move.snapshot.revision.url)
        guard !collision, isCurrent(move.context, in: model) else {
            await preserveCurrentDocumentAfterStaleInitialMove(in: model)
            if collision, lifecycleGeneration == move.context.generation,
               let current = model.activeDocument, current.id == move.source.id {
                applyUnavailable(.moveCollidesWithOpenDocument, to: current, model: model)
            }
            return nil
        }
        pendingMove = nil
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
        if await model.tabStore.saveSession(), move.source.state != .clean {
            _ = await move.source.recoveryBuffer.acknowledgeMigration(
                from: move.source.id,
                sourceEpoch: move.source.recoveryEpoch,
                to: replacement.id,
                destinationEpoch: replacement.recoveryEpoch
            )
        }
        coordinator?.scheduleSaveSession()
        return accepted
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
