import FileCore
import Foundation

@MainActor
extension WorkspaceModel {
    func noteRewrite(from prior: FileRevision?, to published: FileRevision?) {
        if let rewrite = FileRewrite(prior: prior, published: published) {
            onDocumentWritten?(rewrite)
        }
    }

    func shouldSurfaceSaveFailure(
        for document: FileDocument,
        context: SaveContext,
        error _: Error
    ) -> Bool {
        guard isLatestSave(context), owningTabID(of: document) != nil else { return false }
        // Relevance is ownership — the latest save of the same document
        // lifetime — not equality with the attempted text: a failure the user
        // is waiting on must be visible even if they typed (or edited and
        // undid) meanwhile. The document stays dirty and its text, undo
        // history and recovery are untouched (#183 F15).
        return true
    }

    /// After the off-main destination read the user may have typed. That is not a reason to abandon an explicit
    /// command: `applySaveAs` merges later edits into the rebound document. Only a different document (closed,
    /// replaced, another lifetime) cancels; the owning tab need not be the active one.
    func documentLifetimeIsOpen(with expected: FileDocument) -> Bool {
        owningTabID(of: expected) != nil
    }

    func isLatestSave(_ context: SaveContext) -> Bool {
        latestSaveGenerationByDocumentID[context.documentID] == context.generation
    }

    func saveAsReplacement(saved: FileDocument, source: FileDocument, context: SaveContext) -> FileDocument? {
        guard isLatestSave(context), let tabID = owningTabID(of: source),
              let current = tabStore.tabs.first(where: { $0.id == tabID })?.document else { return nil }
        return isCurrent(source, inTab: tabID) ? saved : current.rebindingSavedDestination(from: saved)
    }

    func sameSaveAsSnapshot(_ lhs: FileDocument, _ rhs: FileDocument) -> Bool {
        lhs.id == rhs.id && lhs.fileURL?.standardizedFileURL == rhs.fileURL?.standardizedFileURL
            && lhs.recoveryEpoch == rhs.recoveryEpoch && lhs.text.isExactlyEqual(to: rhs.text) && lhs.state == rhs.state
            && lhs.mutationGeneration == rhs.mutationGeneration && lhs.pendingExternalRevision == rhs
            .pendingExternalRevision
    }

    func persistDestinationDraft(
        _ replacement: FileDocument, from source: FileDocument, staged: FileDocument? = nil
    ) async -> Bool {
        if replacement.id == source.id, replacement.recoveryEpoch != source.recoveryEpoch {
            return await (try? replacement.recoveryBuffer.persistSuccessor(
                replacement, replacing: source, staged: staged
            )) == true
        }
        return await replacement.persistRecovery()
    }

    func finalizeSaveAsRecovery(
        _ replacement: FileDocument,
        source document: FileDocument,
        context: SaveContext
    ) async -> SaveAsRecoveryOutcome {
        if document.id == replacement.id {
            guard await persistDestinationDraft(replacement, from: document) else {
                enqueueSaveAsRetry(.persist(for: replacement), source: document,
                                   replacement: replacement, context: context, phase: .publishDestination)
                lastError = .recoveryCleanupRequired(replacement.fileURL ?? URL(fileURLWithPath: replacement.id))
                return .failed
            }
            return .readyToPublish
        }
        if replacement.state == .clean {
            let destinationCleanup = await replacement.recoveryBuffer.removeWithOutcome(
                for: replacement.id, version: replacement.mutationGeneration, epoch: replacement.recoveryEpoch
            )
            guard destinationCleanup.isAbsent else {
                registerPendingRecovery(.remove(for: replacement))
                lastError = recoveryCleanupError(destinationCleanup, document: replacement)
                return .failed
            }
            return .readyToPublish
        }
        let migration = await document.recoveryBuffer.migrateWithOutcome(
            from: document.id, to: replacement.id, content: replacement.text,
            version: replacement.mutationGeneration, sourceEpoch: document.recoveryEpoch,
            destinationEpoch: replacement.recoveryEpoch
        )
        guard migration.isComplete else {
            enqueueSaveAsRetry(.migrate(source: document, destination: replacement), source: document,
                               replacement: replacement, context: context, phase: .publishDestination)
            lastError = recoveryMigrationError(migration, document: document)
            return .failed
        }
        return .migrationPending
    }

    func retireFormerSaveAsSource(_ source: FileDocument, replacing destination: FileDocument) async -> Bool {
        guard source.id != destination.id || source.recoveryEpoch != destination.recoveryEpoch else { return true }
        let pending = PendingRecoveryCleanupAction.retire(for: source)
        let outcome = await source.recoveryBuffer.retireWithOutcome(for: source.id, epoch: source.recoveryEpoch)
        guard outcome.isAbsent else {
            registerPendingRecovery(pending)
            lastError = recoveryCleanupError(outcome, document: source)
            return false
        }
        pendingRecoveryCleanupActions.remove(pending)
        return true
    }

    func publishSaveAsSession() async -> Bool {
        if let saveAsSessionPublisher {
            return await saveAsSessionPublisher()
        }
        return await tabStore.saveSession()
    }

    /// A completed migration can already own an identical destination record
    /// at this exact version. `saveCurrentLifetime` correctly rejects that
    /// duplicate write; verify the immutable bytes instead of treating the
    /// no-op as an unsafe recovery failure.
    func recoverySnapshotIsDurable(
        for document: FileDocument, from source: FileDocument? = nil, staged: FileDocument? = nil
    ) async -> Bool {
        if let source, document.id == source.id, document.recoveryEpoch != source.recoveryEpoch {
            return await persistDestinationDraft(document, from: source, staged: staged)
        }
        guard document.state != .clean else { return true }
        if await document.persistRecovery() {
            return true
        }
        do {
            // Exact scalar comparison: canonical `==` calls U+212B and U+00C5 equal, so after replacing one with the
            // other a failed recovery write looked durable because the OLD recorded text compared equal.
            return try await document.recoveryBuffer.load(
                for: document.id,
                epoch: document.recoveryEpoch
            )?.isExactlyEqual(to: document.text) ?? false
        } catch {
            return false
        }
    }

    /// A retry must never remove or fence a recovery payload that has become
    /// the active document's newer state. Rotate and persist that state first,
    /// then replay the cleanup against the captured lifetime only.
    func preserveEditedCleanupDocument(for pending: PendingRecoveryCleanupAction) async -> Bool {
        // Publishing the same path retires the previous epoch only. The
        // active successor can keep edits and its existing redirect.
        if let continuation = pendingSaveAsRecoveryContinuations[pending],
           continuation.source.id == continuation.replacement.id {
            if pending.kind == .publishSession {
                return true
            }
            // The session already names this epoch. Acknowledgement only
            // removes a redirect. Preserve edits in the published epoch.
            if pending.kind == .acknowledgeMigration,
               let tab = tabStore.tabs.first(where: { isSameDocumentLifetime($0.document, continuation.replacement) }) {
                let current = tab.document
                guard await recoverySnapshotIsDurable(for: current), isCurrent(current, inTab: tab.id) else {
                    lastError = .recoveryCleanupRequired(current.fileURL ?? URL(fileURLWithPath: current.id))
                    return false
                }
                return true
            }
        }
        // The edited document may be in ANY tab: a user who switched away after the failed cleanup must not have the
        // newer, unsaved recovery payload deleted by the replay just because its tab is not the active one.
        guard let tab = tabStore.tabs.first(where: {
            $0.document.id == pending.documentID && $0.document.recoveryEpoch == pending.epoch
        }), !pending.matches(tab.document)
        else { return true }
        let current = tab.document
        let tabID = tab.id
        do {
            let replacement = try await current.withFreshRecoveryLifetime(preparedBy: current.recoveryBuffer)
            guard isCurrent(current, inTab: tabID), await replacement.persistRecovery() else {
                lastError = .recoveryCleanupRequired(current.fileURL ?? URL(fileURLWithPath: current.id))
                return false
            }
            await afterRecoveryRetryPersistence?()
            // The persistence above suspended: a newer edit must not be replaced by the older rotated payload.
            guard isCurrent(current, inTab: tabID) else {
                lastError = .recoveryCleanupRequired(current.fileURL ?? URL(fileURLWithPath: current.id))
                return false
            }
            tabStore.updateDocument(inTab: tabID) { _ in replacement }
            guard await rekeySaveAsContinuationIfNeeded(from: pending, to: replacement) else {
                lastError = .recoveryCleanupRequired(replacement.fileURL ?? URL(fileURLWithPath: replacement.id))
                return false
            }
            return true
        } catch {
            lastError = .recoveryCleanupRequired(current.fileURL ?? URL(fileURLWithPath: current.id))
            return false
        }
    }

    /// A retry action is keyed by its immutable captured lifetime. Once a
    /// newer edit has been rotated into a fresh epoch, replace both keys as
    /// one main-actor transaction. The old migration redirect stays durable
    /// until the successor is canonically published and acknowledged.
    private func rekeySaveAsContinuationIfNeeded(
        from action: PendingRecoveryCleanupAction,
        to replacement: FileDocument
    ) async -> Bool {
        guard let continuation = pendingSaveAsRecoveryContinuations[action] else { return false }
        let migration = await replacement.recoveryBuffer.migrateWithOutcome(
            from: continuation.source.id,
            to: replacement.id,
            content: replacement.text,
            version: replacement.mutationGeneration,
            sourceEpoch: continuation.source.recoveryEpoch,
            destinationEpoch: replacement.recoveryEpoch
        )
        guard migration.isComplete else { return false }
        let successor = PendingRecoveryCleanupAction.migrate(source: continuation.source, destination: replacement)
        let successorContinuation = continuation
            .withReplacement(replacement)
            .withPhase(.publishDestination)
        completePendingRecovery(action)
        registerPendingRecovery(successor, continuation: successorContinuation)
        return true
    }

    func cast(_ error: Error) -> FileStoreError {
        error as? FileStoreError ?? .readFailed(underlying: error)
    }

    func workspaceError(for error: Error) -> WorkspaceError {
        let fileStoreError = cast(error)
        if case let .conditionalPublicationRecoveryRequired(url) = fileStoreError {
            return .conditionalPublicationRecoveryRequired(url)
        }
        // Name the encoding the write actually attempted: a queued save can
        // inherit an accepted encoding change (#183 F10).
        if case let .textNotRepresentable(attempted) = fileStoreError {
            return .textNotRepresentable(encodingName: attempted.displayName)
        }
        return .saveFailed(underlying: fileStoreError)
    }

    func recoveryCleanupError(_ result: RecoveryCleanupResult, document: FileDocument) -> WorkspaceError {
        switch result {
        case .removed, .alreadyAbsent:
            .recoveryCleanupRequired(document.fileURL ?? URL(fileURLWithPath: document.id))
        case let .failed(error):
            .recoveryCleanupRequired(recoveryURL(from: error, fallback: document))
        }
    }

    func recoveryMigrationError(_ outcome: RecoveryMigrationOutcome, document: FileDocument) -> WorkspaceError {
        switch outcome {
        case let .failed(error):
            .recoveryCleanupRequired(recoveryURL(from: error, fallback: document))
        case let .sourceRetained(result):
            recoveryCleanupError(result, document: document)
        case .migrated, .rejected:
            .recoveryCleanupRequired(document.fileURL ?? URL(fileURLWithPath: document.id))
        }
    }

    func recoveryURL(from error: RecoveryBufferError, fallback _: FileDocument) -> URL {
        switch error {
        case let .markerWriteFailed(url, _), let .removalFailed(url, _), let .writeFailed(url, _),
             let .verificationFailed(url):
            url
        }
    }
}

struct SaveContext: Sendable {
    let documentID: String
    let generation: UInt
    /// `lastError`'s revision when the save began, so a late success cannot
    /// erase an error another operation published meanwhile (#183 F15).
    let errorRevision: UInt64
}

struct PendingRecoveryCleanupAction: Sendable, Hashable {
    enum Kind: Sendable, Hashable {
        case remove, retire, persist, migrate, acknowledgeMigration, publishSession
    }

    let kind: Kind
    let documentID: String
    let epoch: UUID
    let mutationGeneration: UInt
    let text: String
    let state: FileDocumentState
    let sourceDocumentID: String?
    let sourceEpoch: UUID?
    let recoveryBuffer: RecoveryBuffer?

    static func remove(for document: FileDocument) -> Self {
        Self(kind: .remove, document: document)
    }

    static func retire(for document: FileDocument) -> Self {
        Self(kind: .retire, document: document)
    }

    static func persist(for document: FileDocument) -> Self {
        Self(kind: .persist, document: document)
    }

    static func migrate(source: FileDocument, destination: FileDocument) -> Self {
        Self(
            kind: .migrate,
            document: destination,
            source: source
        )
    }

    static func acknowledgeMigration(source: FileDocument, destination: FileDocument) -> Self {
        Self(
            kind: .acknowledgeMigration,
            document: destination,
            source: source
        )
    }

    static func publishSession(for document: FileDocument) -> Self {
        Self(kind: .publishSession, document: document)
    }

    func matches(_ document: FileDocument) -> Bool {
        document.id == documentID && document.recoveryEpoch == epoch
            && document.mutationGeneration == mutationGeneration && document.text.isExactlyEqual(to: text) && document
            .state == state
    }

    /// Identity is the action's kind and the exact lifetime(s) it targets — for
    /// a migration both the source and destination lifetimes. It deliberately
    /// excludes the captured payload (text, mutation, state), which a later
    /// failure for the same lifetime must be able to replace; see
    /// `WorkspaceModel.registerPendingRecovery(_:continuation:)` (#183 F01).
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.kind == rhs.kind && lhs.documentID == rhs.documentID && lhs.epoch == rhs.epoch
            && lhs.sourceDocumentID == rhs.sourceDocumentID && lhs.sourceEpoch == rhs.sourceEpoch
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(kind); hasher.combine(documentID); hasher.combine(epoch)
        hasher.combine(sourceDocumentID); hasher.combine(sourceEpoch)
    }

    /// Whether `other` (same identity) captured the same payload, i.e. the same
    /// document version, so completing one completes the other.
    func hasSamePayload(as other: Self) -> Bool {
        mutationGeneration == other.mutationGeneration && state == other.state && text.isExactlyEqual(to: other.text)
    }

    private init(kind: Kind, document: FileDocument) {
        self.init(kind: kind, document: document, source: nil)
    }

    private init(kind: Kind, document: FileDocument, source: FileDocument?) {
        self.kind = kind; documentID = document.id; epoch = document.recoveryEpoch
        mutationGeneration = document.mutationGeneration; text = document.text; state = document.state
        sourceDocumentID = source?.id; sourceEpoch = source?.recoveryEpoch; recoveryBuffer = document.recoveryBuffer
    }
}

struct SaveAsRecoveryContinuation: Sendable {
    let source: FileDocument
    let replacement: FileDocument
    let context: SaveContext
    let phase: SaveAsRecoveryRetryPhase
    func withPhase(_ phase: SaveAsRecoveryRetryPhase) -> Self {
        Self(
            source: source,
            replacement: replacement,
            context: context,
            phase: phase
        )
    }

    func withReplacement(_ replacement: FileDocument) -> Self {
        Self(
            source: source,
            replacement: replacement,
            context: context,
            phase: phase
        )
    }
}

enum SaveAsRecoveryRetryPhase: Sendable { case publishDestination, sessionPublished, retireSource }
enum SaveAsRecoveryOutcome { case readyToPublish, migrationPending, failed }
