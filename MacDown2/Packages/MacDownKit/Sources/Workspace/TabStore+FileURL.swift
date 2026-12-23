import FileCore
import Foundation

public extension TabStore {
    private struct RenameChange {
        let index: Int
        let tabID: UUID
        let document: FileDocument
        let replacement: FileDocument
    }

    private struct AppliedRecoveryMigration {
        let change: RenameChange
        let rollbackEpoch: UUID
        var unpublishedRefresh: UUID?
    }

    private enum RecoveryMigrationAttempt {
        case completed([AppliedRecoveryMigration])
        case failed([AppliedRecoveryMigration])
    }

    /// Returns the tab for a standardized file URL, if open.
    func tabID(forFileURL url: URL) -> UUID? {
        tabs.first { tab in
            tab.document.fileURL.map { PhysicalFileIdentity.matches($0, url) } ?? false
        }?.id
    }

    /// Applies an in-app move/rename to an open document. External watcher
    /// events deliberately do not call this; that is E18 territory.
    @discardableResult
    func documentWasRenamed(
        from old: URL, to new: URL,
        admitting: @MainActor (WorkspaceTab, URL) -> Bool = { _, _ in true }
    ) async -> Bool {
        let oldRoot = old.standardizedFileURL
        let newRoot = new.standardizedFileURL
        var changes: [RenameChange] = []
        for (index, tab) in tabs.enumerated() {
            let document = tab.document
            guard let fileURL = document.fileURL?.standardizedFileURL,
                  let remapped = remappedFileURL(fileURL, from: oldRoot, to: newRoot),
                  admitting(tab, remapped)
            else { continue }
            do {
                let replacement = try await document.renamed(to: remapped, preparedBy: document.recoveryBuffer)
                await onRenameReplacementPrepared?(document)
                // Epoch minting suspends. If the tab changed while it was
                // suspended, retain the current identity rather than publish
                // this stale replacement over the user's newer text.
                let change = RenameChange(index: index, tabID: tab.id, document: document, replacement: replacement)
                guard mayPublish(change, admitting: admitting) else { continue }
                changes.append(change)
            } catch {
                return false
            }
        }
        switch await migrateDirtyRenameRecoveries(changes) {
        case let .failed(appliedMigrations):
            let abandoned = await rollbackRecoveryMigrations(appliedMigrations, admitting: admitting)
            if await publishRenameSession() {
                _ = await acknowledgeRecoveryMigrations(abandoned, published: [])
            }
            return false
        case let .completed(appliedMigrations):
            return await publishRenamedTabs(changes, migrations: appliedMigrations, admitting: admitting)
        }
    }

    private func mayPublish(
        _ change: RenameChange,
        admitting: @MainActor (WorkspaceTab, URL) -> Bool
    ) -> Bool {
        guard isCurrentRenameSource(change.document, at: change.index),
              tabs[change.index].id == change.tabID,
              let destination = change.replacement.fileURL,
              admitting(tabs[change.index], destination)
        else { return false }
        return !tabs.contains { tab in
            guard tab.id != change.tabID, let url = tab.document.fileURL else { return false }
            return PhysicalFileIdentity.matches(url, destination)
        }
    }

    private func isCurrentRenameSource(_ document: FileDocument, at index: Int) -> Bool {
        guard tabs.indices.contains(index) else { return false }
        let current = tabs[index].document
        return current.id == document.id
            && current.fileURL?.standardizedFileURL == document.fileURL?.standardizedFileURL
            && current.recoveryEpoch == document.recoveryEpoch
            && current.text.isExactlyEqual(to: document.text)
            && current.state == document.state
            && current.mutationGeneration == document.mutationGeneration
    }

    private func migrateDirtyRenameRecoveries(_ changes: [RenameChange]) async -> RecoveryMigrationAttempt {
        var appliedMigrations: [AppliedRecoveryMigration] = []
        for change in changes where change.document.state != .clean {
            let rollbackEpoch: UUID
            do {
                rollbackEpoch = try await change.document.recoveryBuffer.mintRecoveryEpoch()
            } catch {
                return .failed(appliedMigrations)
            }
            let outcome = await change.document.recoveryBuffer.migrateWithOutcome(
                from: change.document.id,
                to: change.replacement.id,
                content: change.replacement.text,
                version: change.replacement.mutationGeneration,
                sourceEpoch: change.document.recoveryEpoch,
                destinationEpoch: change.replacement.recoveryEpoch
            )
            guard outcome.isComplete else {
                return .failed(appliedMigrations)
            }
            appliedMigrations.append(AppliedRecoveryMigration(
                change: change,
                rollbackEpoch: rollbackEpoch
            ))
            await onRenameRecoveryMigrationCompleted?(change.document)
        }
        return .completed(appliedMigrations)
    }

    /// Revalidates every captured source after the migration awaits. A stale
    /// source is never replaced by its prepared URL/text snapshot. If its
    /// migration already retired the source lifetime, preserve the current
    /// text under a fresh lifetime before keeping that current identity.
    private func publishRenamedTabs(
        _ changes: [RenameChange],
        migrations: [AppliedRecoveryMigration],
        admitting: @MainActor (WorkspaceTab, URL) -> Bool
    ) async -> Bool {
        let migratedIndexes = Set(migrations.map(\.change.index))
        var reconciledIndexes: Set<Int> = []

        // Preserving one stale tab suspends while it mints and persists a new
        // recovery lifetime. Revalidate the entire batch after every such
        // pass: another tab can change during that await and must not receive
        // its earlier rename snapshot at final publication.
        while true {
            let stale = changes.filter {
                !reconciledIndexes.contains($0.index) && !mayPublish($0, admitting: admitting)
            }
            guard let change = stale.first else {
                let currentChanges = changes.filter { !reconciledIndexes.contains($0.index) }
                // The final session contains either a visible rename
                // replacement or a freshly persisted reconciled identity for
                // every source. Only after that one consistent publication
                // may every completed migration be acknowledged.
                guard !currentChanges.isEmpty || !reconciledIndexes.isEmpty else { return true }
                for accepted in currentChanges {
                    tabs[accepted.index].document = accepted.replacement
                }
                guard await publishRenameSession() else { return false }
                return await acknowledgeRecoveryMigrations(migrations, published: Set(currentChanges.map(\.tabID)))
            }

            reconciledIndexes.insert(change.index)
            guard migratedIndexes.contains(change.index) else { continue }
            guard await preserveCurrentRenameSource(change) else { return false }
        }
    }

    private func preserveCurrentRenameSource(_ change: RenameChange, epoch: UUID? = nil) async -> Bool {
        while let index = tabs.firstIndex(where: { $0.id == change.tabID }) {
            let current = tabs[index].document
            guard current.id == change.document.id, current.recoveryEpoch == change.document.recoveryEpoch else {
                return false
            }
            do {
                let replacement: FileDocument = if let epoch {
                    current.withReplacementRecoveryLifetime(epoch)
                } else {
                    try await current.withFreshRecoveryLifetime(preparedBy: current.recoveryBuffer)
                }
                await onRenamePreservationPrepared?(current)
                guard isCurrentRenameSource(current, at: index), tabs[index].id == change.tabID else { continue }
                guard await replacement.persistRecovery() else { return false }
                guard isCurrentRenameSource(current, at: index), tabs[index].id == change.tabID else { continue }
                tabs[index].document = replacement
                return true
            } catch {
                return false
            }
        }
        return false
    }

    private func publishRenameSession() async -> Bool {
        if let renameSessionPublisher {
            return await renameSessionPublisher()
        }
        return await saveSession()
    }

    private func acknowledgeRecoveryMigrations(
        _ migrations: [AppliedRecoveryMigration], published: Set<UUID>
    ) async -> Bool {
        for applied in migrations {
            let acknowledged = await applied.change.document.recoveryBuffer.acknowledgeMigration(
                from: applied.change.document.id,
                sourceEpoch: applied.change.document.recoveryEpoch,
                to: applied.change.replacement.id,
                destinationEpoch: applied.change.replacement.recoveryEpoch
            )
            guard acknowledged.isAbsent else { return false }
            if !published.contains(applied.change.tabID) {
                // The saved session now points at the preserved original.
                // Remove only our own abandoned copy, never a new owner's.
                let unused = applied.change.replacement
                let epochs = [unused.recoveryEpoch, applied.unpublishedRefresh].compactMap(\.self)
                for epoch in epochs {
                    let cleanup = await unused.recoveryBuffer.retireWithOutcome(for: unused.id, epoch: epoch)
                    guard cleanup.isAbsent else { return false }
                }
            }
        }
        return true
    }

    /// Finishes redirects left by a prior process after the destination
    /// identity is present in the restored session. A failed acknowledgement
    /// remains in the durable ledger for the next activation.
    func acknowledgePendingRecoveryMigrations(published: WorkspaceSession) async {
        guard let migrations = try? await recoveryBuffer.pendingMigrations() else { return }
        for migration in migrations where tabs.contains(where: {
            $0.document.id == migration.destinationDocumentID
                && $0.document.recoveryEpoch.uuidString.lowercased() == migration.destinationEpoch
        }) {
            // A temporary launch store can have followed a same-file
            // redirect while the canonical session still names its source.
            guard published.tabs.contains(where: {
                ($0.fileURL?.standardizedFileURL.absoluteString ?? $0.untitledDocumentID) ==
                    migration.destinationDocumentID && $0.documentRecoveryEpoch?.uuidString.lowercased() ==
                    migration.destinationEpoch
            }) else { continue }
            guard let sourceEpoch = UUID(uuidString: migration.sourceEpoch),
                  let destinationEpoch = UUID(uuidString: migration.destinationEpoch)
            else { continue }
            _ = await recoveryBuffer.acknowledgeMigration(
                from: migration.sourceDocumentID,
                sourceEpoch: sourceEpoch,
                to: migration.destinationDocumentID,
                destinationEpoch: destinationEpoch
            )
        }
    }

    /// A batch only publishes the renamed documents once every dirty recovery
    /// migration has completed. If a later migration fails, migrate completed
    /// recovery records back under their original document IDs with fresh
    /// lifetimes; the visible tabs keep their original URLs and IDs.
    private func rollbackRecoveryMigrations(
        _ migrations: [AppliedRecoveryMigration],
        admitting: @MainActor (WorkspaceTab, URL) -> Bool
    ) async -> [AppliedRecoveryMigration] {
        var abandoned: [AppliedRecoveryMigration] = []
        for var applied in migrations.reversed() {
            let change = applied.change
            let rollback = await change.document.recoveryBuffer.migrateWithOutcome(
                from: change.replacement.id,
                to: change.document.id,
                content: change.document.text,
                version: change.replacement.mutationGeneration,
                sourceEpoch: change.replacement.recoveryEpoch,
                destinationEpoch: applied.rollbackEpoch
            )
            if rollback.isComplete {
                // A second migration can fail long after this tab's first
                // edit. Publish the live draft into the reverse lifetime.
                _ = await preserveCurrentRenameSource(change, epoch: applied.rollbackEpoch)
                continue
            }
            // A failed reverse can only use the forward destination while
            // it is still ours. Recheck after each recovery write.
            if mayPublish(change, admitting: admitting) {
                let refreshed = await refreshForwardRecovery(afterFailedRollback: change)
                if mayPublish(change, admitting: admitting) {
                    tabs[change.index].document = refreshed ?? change.replacement
                    continue
                }
                applied.unpublishedRefresh = refreshed?.recoveryEpoch
            }
            if await preserveCurrentRenameSource(change) {
                abandoned.append(applied)
            }
        }
        return abandoned
    }

    private func refreshForwardRecovery(afterFailedRollback change: RenameChange) async -> FileDocument? {
        do {
            let refreshed = try await change.replacement.withFreshRecoveryLifetime(
                preparedBy: change.replacement.recoveryBuffer
            )
            guard try await refreshed.recoveryBuffer.saveCurrentLifetime(
                content: refreshed.text,
                for: refreshed.id,
                version: refreshed.mutationGeneration,
                epoch: refreshed.recoveryEpoch
            ) else { return nil }
            return refreshed
        } catch {
            return nil
        }
    }

    /// Applies a deletion policy to an open document after the filesystem
    /// mutation was accepted.
    func documentFileWasDeleted(at url: URL) -> DeletedDocumentOutcome {
        let deletedRoot = url.standardizedFileURL
        guard let index = tabs.firstIndex(where: { tab in
            guard let fileURL = tab.document.fileURL?.standardizedFileURL else { return false }
            return PhysicalFileIdentity.matches(fileURL, deletedRoot)
                || fileURL.pathComponents.starts(with: deletedRoot.pathComponents)
        }) else { return .notOpen }
        let id = tabs[index].id
        if tabs[index].document.state == .clean {
            removeTab(at: index)
            persist()
            return .closedCleanTab(id)
        }
        return .needsPrompt(id)
    }

    private func remappedFileURL(_ url: URL, from old: URL, to new: URL) -> URL? {
        if PhysicalFileIdentity.matches(url, old) {
            return new.standardizedFileURL
        }
        let components = url.pathComponents
        guard components.starts(with: old.pathComponents) else { return nil }
        let suffix = components.dropFirst(old.pathComponents.count).joined(separator: "/")
        if suffix.isEmpty {
            return new.standardizedFileURL
        }
        return new.appendingPathComponent(suffix, isDirectory: false).standardizedFileURL
    }
}
