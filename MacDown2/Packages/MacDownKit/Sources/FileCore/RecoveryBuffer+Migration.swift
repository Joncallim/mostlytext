import Foundation

extension RecoveryBuffer {
    func writeMigrationDestination(
        _ content: String,
        id: String,
        version: UInt?,
        epoch: String?,
        returningFrom sources: [RecoveryLifetime] = []
    ) -> RecoveryMigrationOutcome? {
        do {
            // Matching bytes from a failed attempt do not establish
            // ownership. A new opening may have superseded this one.
            guard canMigrate(to: id, epoch: epoch, returningFrom: sources) else { return .rejected }
            try FileManager.default.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
            let destination = recoveryURL(for: id, epoch: epoch)
            let accepted = destinationAlreadyContains(content, at: destination, for: id, version: version, epoch: epoch)
            if !accepted {
                if let epoch, case .recovered = liveEpochs[epoch] {
                    return .rejected
                }
                guard canApply(version, kind: .persist, for: id, epoch: epoch),
                      try authorizeLifetime(id, epoch: epoch, maySupersede: true)
                else { return .rejected }
                // Durable: the ledger redirect recorded next is flushed (#449) and the source is deleted after it,
                // so the destination bytes must not be the only unflushed link in that chain.
                try DurableFileWriter.write(Data(content.utf8), to: destination)
                guard try Self.readExactUTF8(at: destination).isExactlyEqual(to: content) else {
                    return .failed(.verificationFailed(destination))
                }
                record(version, kind: .persist, for: id, epoch: epoch)
                activateLifetime(id, epoch: epoch)
            }
        } catch {
            return .failed(.writeFailed(recoveryURL(for: id, epoch: epoch), errorCode(error)))
        }
        return nil
    }

    func retireMigrationSource(
        _ id: String,
        version: UInt?,
        epoch: String?,
        destinationID: String,
        destinationEpoch: String?
    ) -> RecoveryMigrationOutcome {
        if let epoch {
            let lifetime = RecoveryLifetime(documentID: id, epoch: epoch)
            guard let destinationEpoch else {
                return .failed(.verificationFailed(recoveryURL(for: destinationID, epoch: nil)))
            }
            let destination = RecoveryLifetime(documentID: destinationID, epoch: destinationEpoch)
            let staged = stageMigration(from: lifetime, to: destination)
            guard staged.isAbsent else { return .sourceRetained(staged) }

            let cleanup = removeRecoveryFile(
                at: recoveryURL(for: id, epoch: epoch),
                sourceRemoval: true
            )
            guard cleanup.isAbsent else {
                // A hook can fail after deletion to model a process crash.
                // Keep the durable source→destination record whenever source
                // bytes are already gone so restart recovery follows it.
                if FileManager.default.fileExists(atPath: recoveryURL(for: id, epoch: epoch).path) {
                    // The source bytes survived, so this migration has not
                    // crossed its durable publication boundary. Remove the
                    // staged redirect rather than teaching a later restore to
                    // prefer a destination the caller never published.
                    _ = finishMigration(lifetime, destination: destination)
                    return .sourceRetained(cleanup)
                }
                return .failed(recoveryError(from: cleanup))
            }

            let retirement = markLifetimeRetired(lifetime)
            guard retirement.isAbsent else {
                // Keep the staged intent: source bytes are gone, and a late
                // write must not resurrect this old lifetime.
                return .failed(recoveryError(from: retirement))
            }
            // Migration retirements create the same diagnostic markers as
            // ordinary closes. Compact them here as well so repeated rename
            // and Save As cycles cannot bypass the global marker bound.
            compactMarkers()
            // Deliberately retain the source -> destination redirect. The
            // caller must first durably publish the replacement identity to
            // its session and then explicitly acknowledge this migration.
            // A crash in that interval can still restore the draft through
            // the former session identity.
        } else {
            let cleanup = removeRecoveryFile(at: recoveryURL(for: id, epoch: epoch), sourceRemoval: true)
            guard cleanup.isAbsent else { return .sourceRetained(cleanup) }
            record(version, kind: .remove, for: id, epoch: epoch)
        }
        return .migrated
    }

    private func recoveryError(from outcome: RecoveryCleanupResult) -> RecoveryBufferError {
        if case let .failed(error) = outcome {
            return error
        }
        return .verificationFailed(recoveryDirectory)
    }
}

package extension RecoveryBuffer {
    /// Save As can replace the file at its original URL. Keep the old session
    /// usable until its successor has been verified. Unlike a rename, the
    /// document ID is unchanged and the two drafts have distinct epoch files.
    func persistSuccessor(
        _ document: FileDocument, replacing source: FileDocument, staged: FileDocument? = nil
    ) throws -> Bool {
        try loadFenceLedgerIfNeeded()
        let id = document.id
        let from = source.recoveryEpoch.uuidString.lowercased()
        let nextEpoch = document.recoveryEpoch.uuidString.lowercased()
        let previous = RecoveryLifetime(documentID: id, epoch: from)
        guard document.recoveryBuffer === self, source.recoveryBuffer === self,
              source.id.utf8.elementsEqual(id.utf8), from != nextEpoch, liveEpochs[nextEpoch] == .minted,
              let generation = RecoveryLifetimeEpoch.generation(for: nextEpoch),
              generation > (RecoveryLifetimeEpoch.generation(for: from) ?? 0)
        else { return false }
        let current = fenceLedger.currentByDocument[documentDigest(id)]
        let version = document.mutationGeneration
        let clean = document.state == .clean
        let url = recoveryURL(for: id, epoch: nextEpoch)
        if current == nextEpoch {
            let recorded = RecoveryMigrationRecord(destinationDocumentID: id, destinationEpoch: nextEpoch)
            guard fenceLedger.migrations[previous.fenceKey] == recorded else { return false }
            if clean {
                guard try clearSupersededDraft(document, staged: nil) else { return false }
                record(version, kind: .remove, for: id, epoch: nextEpoch)
                return true
            }
            return try hasRecordedSnapshot(content: document.text, for: id, version: version,
                                           epoch: document.recoveryEpoch) ||
                saveCurrentLifetime(content: document.text, for: id, version: version, epoch: document.recoveryEpoch)
        }
        let kind: RecoveryMutation.Kind = clean ? .remove : .persist
        guard current == nil || current == from,
              fenceLedger.migrations[previous.fenceKey] == nil,
              canRemoveSource(id, version: version, epoch: from),
              canApply(version, kind: kind, for: id, epoch: nextEpoch)
        else { return false }

        // The old session must also find the first edit *after* a clean
        // handoff, even when publishing the new session fails.
        if clean {
            guard try clearSupersededDraft(document, staged: staged) else { return false }
        } else {
            try FileManager.default.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
            try DurableFileWriter.write(Data(document.text.utf8), to: url)
            guard try Self.readExactUTF8(at: url).isExactlyEqual(to: document.text) else { return false }
        }
        guard try authorizeLifetime(id, epoch: nextEpoch, maySupersede: true, preceding: previous) else { return false }
        record(version, kind: kind, for: id, epoch: nextEpoch)
        activateLifetime(id, epoch: nextEpoch)
        return true
    }

    /// An interrupted ownership write can leave the new draft in its
    /// private file. A retry may remember those exact bytes as the next
    /// cleanup target, but must never treat this as a published handoff.
    func hasStagedSuccessor(_ document: FileDocument, replacing source: FileDocument) throws -> Bool {
        try loadFenceLedgerIfNeeded()
        let id = document.id
        let previous = source.recoveryEpoch.uuidString.lowercased()
        let epoch = document.recoveryEpoch.uuidString.lowercased()
        let current = fenceLedger.currentByDocument[documentDigest(id)]
        guard source.recoveryBuffer === self, document.recoveryBuffer === self,
              source.id.utf8.elementsEqual(id.utf8), previous != epoch, document.state != .clean,
              liveEpochs[epoch] == .minted, current == nil || current == previous,
              latestMutations[RecoveryLifetime(documentID: id, epoch: epoch)] == nil,
              canApply(document.mutationGeneration, kind: .persist, for: id, epoch: epoch)
        else { return false }
        let url = recoveryURL(for: id, epoch: epoch)
        return try Self.readExactUTF8(at: url).isExactlyEqual(to: document.text)
    }

    /// The writer's bytes won again after an intervening edit. A clean
    /// successor must fence out the discarded version too. If the ledger
    /// write failed, only an exact staged snapshot can authorize removal.
    private func clearSupersededDraft(_ document: FileDocument, staged: FileDocument?) throws -> Bool {
        let id = document.id
        let version = document.mutationGeneration
        let epoch = document.recoveryEpoch.uuidString.lowercased()
        let url = recoveryURL(for: id, epoch: epoch)
        guard canRemoveSource(id, version: version, epoch: epoch) else { return false }
        if try Self.recoveryItemExists(url) {
            if let previous = latestMutations[RecoveryLifetime(documentID: id, epoch: epoch)] {
                guard previous.kind == .persist, version > previous.version else { return false }
            } else {
                guard let staged, staged.recoveryBuffer === self, staged.recoveryEpoch == document.recoveryEpoch,
                      staged.id.utf8.elementsEqual(id.utf8), staged.mutationGeneration < version,
                      staged.state != .clean, try Self.readExactUTF8(at: url).isExactlyEqual(to: staged.text)
                else { return false }
            }
            guard removeRecoveryFile(at: url).isAbsent, try !Self.recoveryItemExists(url) else { return false }
        }
        return true
    }

    struct SessionDraft: Sendable {
        package let content: String?
        package let epoch: UUID?
        package let untitledID: String?
    }

    /// Read the complete session before writing any new ownership. A rollback
    /// may have returned to this document via a different ID. If the draft
    /// still belongs to that other ID, reserve its next lifetime without writing.
    func sessionDraft(for id: String, epoch: UUID?) throws -> SessionDraft {
        let content = try load(for: id, epoch: epoch)
        guard let start = epochIdentifier(epoch) else {
            return SessionDraft(content: content, epoch: epoch, untitledID: nil)
        }
        let current = fenceLedger.currentByDocument[documentDigest(id)]
        var cursor = RecoveryLifetime(documentID: id, epoch: start)
        if let content, fenceLedger.migrations[cursor.fenceKey] != nil,
           let owner = try readableLifetime(for: cursor) {
            if owner.documentID.utf8.elementsEqual(id.utf8) {
                if owner.epoch == current, let resolved = UUID(uuidString: owner.epoch) {
                    return SessionDraft(content: content, epoch: resolved, untitledID: nil)
                }
            } else if let resumed = detachedSessionEpoch(for: owner, from: cursor) {
                return SessionDraft(content: content, epoch: resumed, untitledID: owner.documentID)
            } else {
                // Another file can already own the old path. Do not
                // grant the rescued draft permission to save over it.
                let fresh = try mintRecoveryEpoch()
                let independent = current == nil || current == start ? nil : fresh.uuidString
                liveEpochs[fresh.uuidString.lowercased()] = .recovered(
                    RecoveredDraft(documentID: independent ?? id, source: cursor, owner: owner, digest: digest(content))
                )
                return SessionDraft(content: content, epoch: fresh, untitledID: independent)
            }
        }
        guard let current else {
            return SessionDraft(content: content, epoch: epoch, untitledID: nil)
        }
        var visited = Set<RecoveryLifetime>()
        while cursor.epoch != current, isRetired(cursor),
              let record = fenceLedger.migrations[cursor.fenceKey],
              record.destinationDocumentID.utf8.elementsEqual(id.utf8) {
            guard visited.insert(cursor).inserted else { throw CocoaError(.fileReadCorruptFile) }
            cursor = RecoveryLifetime(documentID: id, epoch: record.destinationEpoch)
        }
        guard cursor.epoch == current, let resolved = UUID(uuidString: current) else {
            return SessionDraft(content: content, epoch: epoch, untitledID: nil)
        }
        return SessionDraft(content: content, epoch: resolved, untitledID: nil)
    }
}
