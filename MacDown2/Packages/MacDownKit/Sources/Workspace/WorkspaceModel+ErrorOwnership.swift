import FileCore
import Foundation

/// Error publication is operation-owned (#183 F15): an operation that suspends
/// (awaited recovery cleanup, retries) may clear the displayed error on success
/// only if no other operation published or cleared one since it began. User
/// dismissal and an operation's own failures still assign `lastError` directly.
@MainActor
extension WorkspaceModel {
    func recoveryCleanupError(_ result: RecoveryCleanupResult) -> WorkspaceError {
        switch result {
        case .removed, .alreadyAbsent:
            .recoveryCleanupRequired(nil)
        case let .failed(error):
            .recoveryCleanupRequired(recoveryURL(from: error))
        }
    }

    func recoveryMigrationError(_ outcome: RecoveryMigrationOutcome) -> WorkspaceError {
        switch outcome {
        case let .failed(error):
            .recoveryCleanupRequired(recoveryURL(from: error))
        case let .sourceRetained(result):
            recoveryCleanupError(result)
        case .migrated, .rejected:
            .recoveryCleanupRequired(nil)
        }
    }

    func recoveryURL(from error: RecoveryBufferError) -> URL? {
        // A failed creation can name a file that never existed. Retirement
        // markers are internal metadata, not a document the user can recover.
        guard case let .removalFailed(url, _) = error, url.isFileURL,
              url.lastPathComponent.hasSuffix(".recovery.md") else { return nil }
        return url
    }

    /// The retained window cannot close while either action is pending.
    public var hasPendingCloseCleanup: Bool {
        pendingRecoveryCleanupActions.contains { $0.kind == .renewedClose || $0.kind == .reserveClose }
    }

    /// Clears `lastError` unless it changed since `revision` was captured.
    func clearLastError(ifUnchangedSince revision: UInt64) {
        guard errorRevision == revision else { return }
        // An ordinary Save can finish before the retained tab's new
        // recovery key is published. Keep the existing Retry reachable.
        if case .recoveryCleanupRequired = lastError, hasPendingCloseCleanup {
            return
        }
        lastError = nil
    }

    /// The outcome of an awaited cleanup: an error to publish, or a clear that
    /// only applies if the displayed error is still the one this operation saw.
    func publishCleanupResult(_ cleanup: RecoveryCleanupResult, since revision: UInt64) {
        if cleanup.isAbsent {
            clearLastError(ifUnchangedSince: revision)
        } else {
            lastError = recoveryCleanupError(cleanup)
        }
    }
}

/// The button belongs to a single failure. Keep neither a copy of the text
/// nor permission to write an old Save As destination.
public struct SaveFailureRetry: Sendable {
    enum Request: Sendable {
        case save(encoding: FileEncodingMetadata?)
        case saveAs
    }

    let id = UUID()
    let owner: ActiveDocumentIdentity?
    let revision: UInt
    let request: Request
}

@MainActor
public extension WorkspaceModel {
    func canRetrySave(_ retry: SaveFailureRetry) -> Bool {
        guard case let .saveFailed(_, current) = lastError, current.id == retry.id,
              let owner = retry.owner, owner == tabStore.activeDocumentIdentity,
              retry.revision == tabStore.activeIdentityRevision else { return false }
        if case let .save(encoding) = retry.request {
            guard activeDocument?.state != .conflict else { return false }
            if encoding != nil, requiresDestinationToSave {
                return false
            }
        }
        return true
    }

    /// The caller owns the sheet. Never turn a failed copy into an in-place
    /// write, even if the original document still has a writable backing file.
    func retrySave(_ retry: SaveFailureRetry, chooseDestination: @MainActor () async -> Void) async {
        guard canRetrySave(retry), !isSavingActiveDocument else { return }
        switch retry.request {
        case .saveAs:
            await chooseDestination()
        case let .save(encoding):
            let result = await save(isRetry: false, destinationPolicy: .reportRequirement, encodingOverride: encoding)
            if result == .requiresDestination, encoding == nil, canRetrySave(retry) {
                await chooseDestination()
            }
        }
    }
}
