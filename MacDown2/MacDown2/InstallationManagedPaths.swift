import AppSettings
import CryptoKit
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
                moves.append(DraftMove(from: old, to: new, epoch: original.documentRecoveryEpoch))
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
            try await relocateDrafts(moves, in: session, locations: locations)
        }
        if changed, !store.publishInstallationSession(session, expecting: snapshot.rawDigest) {
            throw LegacyMigrationFailure.transactionExists
        }
    }

    private struct DraftMove {
        let sources: Set<String>
        let destination: URL
        let epoch: UUID?

        init(from old: URL, to new: URL, epoch: UUID?) {
            // The session reader uses standardizedFileURL. Older records
            // can use the original spelling, including /private/tmp.
            sources = [old.standardizedFileURL.absoluteString, old.standardized.absoluteString, old.absoluteString]
            destination = new.standardizedFileURL
            self.epoch = epoch
        }

        var target: String {
            destination.absoluteString
        }

        /// Only a matching interrupted move may redirect either lookup.
        func resumingSource(_ links: [RecoveryMigration]) throws -> String? {
            let lifetime = epoch?.uuidString.lowercased()
            var resumed: String?
            for link in links {
                let ownsSource = sources.contains(link.sourceDocumentID)
                let ownsTarget = link.destinationDocumentID == target
                let fromHere = (ownsSource || link.sourceDocumentID == target)
                    && (lifetime == nil || link.sourceEpoch == lifetime)
                let toHere = ownsTarget && (lifetime == nil || link.destinationEpoch == lifetime)
                guard fromHere || toHere else { continue }
                guard ownsSource, ownsTarget, link.sourceEpoch == lifetime,
                      link.destinationEpoch == lifetime, resumed == nil else {
                    throw LegacyMigrationFailure.invalidRecord
                }
                resumed = link.sourceDocumentID
            }
            return resumed
        }

        func payload(in recovery: RecoveryBuffer, links: [RecoveryMigration],
                     preserved: RecoveryBuffer) async throws -> (String, String)? {
            let resuming = try resumingSource(links)
            if let epoch {
                await recovery.adoptRecoveryEpoch(epoch)
            } else {
                for id in sources.union([target]) {
                    guard try await recovery.installationUsesDirectKey(for: id) else {
                        throw LegacyMigrationFailure.invalidRecord
                    }
                }
            }
            var selected: (String, String)?
            for id in sources {
                guard let text = try await recovery.load(for: id, epoch: epoch) else { continue }
                guard selected == nil, resuming == nil || resuming == id else {
                    throw LegacyMigrationFailure.invalidRecord
                }
                selected = (id, text)
            }
            let existing = try await recovery.load(for: target, epoch: epoch)
            guard resuming == nil || existing != nil else { throw LegacyMigrationFailure.invalidRecord }
            if let existing {
                if let (_, text) = selected {
                    guard text.utf8.elementsEqual(existing.utf8) else { throw LegacyMigrationFailure.invalidRecord }
                } else {
                    try await checkLegacyReplay(existing, in: preserved)
                }
            }
            return selected
        }

        private func checkLegacyReplay(_ existing: String, in preserved: RecoveryBuffer) async throws {
            guard epoch == nil else { throw LegacyMigrationFailure.invalidRecord }
            var found = false
            for id in sources {
                guard let text = try await preserved.preservedInstallationDraft(for: id) else { continue }
                guard !found, existing.utf8.elementsEqual(text.utf8) else { throw LegacyMigrationFailure.invalidRecord }
                found = true
            }
            guard found else { throw LegacyMigrationFailure.invalidRecord }
        }
    }

    /// Compare lexical paths under the receiving volume's name rules.
    /// A saved ordinary URL never grants permission to open its target.
    private static func validateDestinations(_ moves: [DraftMove], session: WorkspaceSession, root: URL) throws {
        let values = try root.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        func key(_ url: URL) -> String {
            let path = url.standardizedFileURL.path
            if values.volumeSupportsCaseSensitiveNames == true {
                return path
            }
            return path.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        }
        let paths = session.tabs.compactMap { $0.fileURL.map(key) }
        let counts = Dictionary(grouping: paths, by: { $0 }).mapValues(\.count)
        guard moves.allSatisfy({ counts[key($0.destination)] == 1 }) else {
            throw LegacyMigrationFailure.invalidRecord
        }
    }

    private struct DraftTransfer {
        let move: DraftMove
        let source: String
        let digest: SHA256.Digest
    }

    /// Preflight every owner before touching any draft. Retain only the
    /// identity and digest between passes, never the whole installation.
    private static func relocateDrafts(_ moves: [DraftMove], in session: WorkspaceSession,
                                       locations: ApplicationStorageLocations) async throws {
        try validateDestinations(moves, session: session, root: locations.dataDirectory)
        let recovery = RecoveryBuffer(recoveryDirectory: locations.recovery)
        let backup = locations.preservedDirectory.appendingPathComponent("Recovery", isDirectory: true)
        let preserved = RecoveryBuffer(recoveryDirectory: backup)
        let links = try await recovery.pendingMigrations()
        var writes: [DraftTransfer] = []
        for move in moves {
            if let (id, text) = try await move.payload(in: recovery, links: links, preserved: preserved) {
                writes.append(DraftTransfer(move: move, source: id, digest: SHA256.hash(data: Data(text.utf8))))
            }
        }
        for transfer in writes {
            let move = transfer.move
            guard let (id, content) = try await move.payload(in: recovery, links: links, preserved: preserved),
                  id == transfer.source, SHA256.hash(data: Data(content.utf8)) == transfer.digest else {
                throw LegacyMigrationFailure.invalidRecord
            }
            let result = await recovery.migrateWithOutcome(
                from: id, to: move.target, content: content, sourceEpoch: move.epoch, destinationEpoch: move.epoch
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
