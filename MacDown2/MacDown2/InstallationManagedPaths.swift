import AppSettings
import FileCore
import FileTree
import Foundation
import Workspace

/// Relocates only files owned by the development installation. Ordinary
/// authored paths and outside bookmark bytes are never rewritten.
@MainActor
enum InstallationManagedPaths {
    static func relocate(from source: URL, to locations: ApplicationStorageLocations) async throws {
        let store = WorkspaceSessionStore(fileURL: locations.session)
        let snapshot = try store.installationSnapshot()
        guard var session = snapshot.session else { return }
        var moves: [DraftMove] = []
        var changed = false
        for index in session.tabs.indices {
            let original = session.tabs[index]
            if let old = original.fileURL, let new = mapped(old, from: source, to: locations.dataDirectory) {
                try validateOwned(new, beneath: locations.dataDirectory)
                moves.append(DraftMove(
                    source: old.standardizedFileURL.absoluteString,
                    destination: new.standardizedFileURL.absoluteString,
                    epoch: original.documentRecoveryEpoch
                ))
                session.tabs[index].fileURL = new
                changed = true
            }
            if let folder = RecentFolderRoots.installationFolder(
                bookmark: original.folderRootBookmark, alias: original.folderRootAlias
            ), let new = mapped(folder, from: source, to: locations.dataDirectory) {
                try validateOwned(new, beneath: locations.dataDirectory)
                guard FileTreeRootIdentity(url: new) != nil else { continue }
                session.tabs[index].folderRootAlias = new
                session.tabs[index].folderRootBookmark = try FolderBookmark.capture(new)
                changed = true
            }
        }
        if !moves.isEmpty {
            try await relocateDrafts(moves, in: session, directory: locations.recovery)
        }
        if changed, !store.publishInstallationSession(session, expecting: snapshot.rawDigest) {
            throw LegacyMigrationFailure.transactionExists
        }
    }

    private struct DraftMove {
        let source: String
        let destination: String
        let epoch: UUID?

        /// Reading a UUID draft can follow a durable redirect. Only the
        /// exact interrupted move is evidence for publishing this path.
        func validate(_ links: [RecoveryMigration]) throws -> Bool {
            let lifetime = epoch?.uuidString.lowercased()
            var resuming = false
            for link in links {
                if lifetime == nil || link.sourceEpoch == lifetime {
                    guard link.sourceDocumentID != destination else { throw LegacyMigrationFailure.invalidRecord }
                    if link.sourceDocumentID == source {
                        guard link.sourceEpoch == lifetime, link.destinationDocumentID == destination,
                              link.destinationEpoch == lifetime else { throw LegacyMigrationFailure.invalidRecord }
                        resuming = true
                    }
                }
                if link.destinationDocumentID == destination, lifetime == nil || link.destinationEpoch == lifetime {
                    guard link.sourceDocumentID == source, link.sourceEpoch == lifetime else {
                        throw LegacyMigrationFailure.invalidRecord
                    }
                }
            }
            return resuming
        }
    }

    /// Validate every touched path against the complete proposed session
    /// before migrating anything in the copied installation. Unrelated
    /// ordinary tabs retain their original URLs.
    private static func relocateDrafts(_ moves: [DraftMove], in session: WorkspaceSession,
                                       directory: URL) async throws {
        let paths = session.tabs.compactMap { $0.fileURL?.standardizedFileURL.absoluteString }
        let counts = Dictionary(grouping: paths, by: { $0 }).mapValues(\.count)
        let recovery = RecoveryBuffer(recoveryDirectory: directory)
        let links = try await recovery.pendingMigrations()
        var writes: [(DraftMove, String)] = []
        for move in moves {
            guard counts[move.destination] == 1 else { throw LegacyMigrationFailure.invalidRecord }
            let resuming = try move.validate(links)
            if let epoch = move.epoch {
                await recovery.adoptRecoveryEpoch(epoch)
            }
            let original = try await recovery.load(for: move.source, epoch: move.epoch)
            let existing = try await recovery.load(for: move.destination, epoch: move.epoch)
            if let original, let existing, !original.utf8.elementsEqual(existing.utf8) {
                throw LegacyMigrationFailure.invalidRecord
            }
            guard !resuming || existing != nil else { throw LegacyMigrationFailure.invalidRecord }
            if let original {
                writes.append((move, original))
            } else if existing != nil, move.epoch != nil {
                // Legacy moves have no UUID redirect between removal and
                // publication. An unlinked UUID draft has no such excuse.
                throw LegacyMigrationFailure.invalidRecord
            }
        }
        for (move, content) in writes {
            let result = await recovery.migrateWithOutcome(
                from: move.source, to: move.destination, content: content,
                sourceEpoch: move.epoch, destinationEpoch: move.epoch
            )
            guard result.isComplete else { throw LegacyMigrationFailure.invalidRecord }
        }
    }

    static func mapped(_ url: URL, from source: URL, to destination: URL) -> URL? {
        let path = url.standardizedFileURL.pathComponents
        let root = source.standardizedFileURL.pathComponents
        guard url.isFileURL, path.starts(with: root) else { return nil }
        return path.dropFirst(root.count).reduce(destination) { $0.appendingPathComponent($1) }.standardizedFileURL
    }

    static func validateOwned(_ url: URL, beneath root: URL) throws {
        let physical = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let expected = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard physical.starts(with: expected) else { throw LegacyMigrationFailure.unsafeStorage }
    }
}
