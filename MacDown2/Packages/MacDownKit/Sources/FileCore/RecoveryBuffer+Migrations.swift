import Foundation

public extension RecoveryBuffer {
    /// Clears a staged source-to-destination redirect only after the caller
    /// has durably published the destination identity. Until this succeeds,
    /// a relaunch restoring the old session identity follows the redirect and
    /// cannot lose the dirty snapshot during a rename/save-as crash window.
    @discardableResult
    func acknowledgeMigration(
        from oldID: String,
        sourceEpoch: UUID,
        to newID: String,
        destinationEpoch: UUID
    ) -> RecoveryCleanupResult {
        do {
            try loadFenceLedgerIfNeeded()
        } catch {
            return .failed(.markerWriteFailed(recoveryFenceURL, errorCode(error)))
        }
        let source = RecoveryLifetime(documentID: oldID, epoch: sourceEpoch.uuidString.lowercased())
        let destination = RecoveryLifetime(documentID: newID, epoch: destinationEpoch.uuidString.lowercased())
        let result = finishMigration(source, destination: destination)
        if result.isAbsent, oldID.utf8.elementsEqual(newID.utf8),
           case let .renewed(original) = liveEpochs[destination.epoch],
           original.documentID.utf8.elementsEqual(oldID.utf8), original.epoch == source.epoch {
            // The published tab can now make its first edit independently.
            guard canRenew(original) else { return .failed(.verificationFailed(recoveryFenceURL)) }
            liveEpochs[destination.epoch] = .minted
        }
        if result.isAbsent, unpublishedSource(for: destination) == source {
            // A clean move can leave the saved path's empty lifetime
            // active. Release only that exact owner after confirmation,
            // so a subsequent Finder Undo can use the path again.
            if isEmptyPredecessor(source) {
                let retirement = retire(source)
                guard retirement.isAbsent else { return retirement }
            }
            confirmPath(from: source, to: destination)
        }
        return result
    }

    /// Returns durable redirects that still await verified session
    /// acknowledgement after a crash or failed publication.
    func pendingMigrations() throws -> [RecoveryMigration] {
        try loadFenceLedgerIfNeeded()
        return fenceLedger.migrations.compactMap { key, record in
            guard let colon = key.firstIndex(of: ":"),
                  let byteCount = Int(key[..<colon])
            else { return nil }
            let start = key.index(after: colon)
            // The epoch never contains `|`, a document path can: split at the LAST one (as the fence-key parsers do).
            guard let separator = key[start...].lastIndex(of: "|"),
                  key[start ..< separator].utf8.count == byteCount
            else { return nil }
            return RecoveryMigration(
                sourceDocumentID: String(key[start ..< separator]),
                sourceEpoch: String(key[key.index(after: separator)...]),
                destinationDocumentID: record.destinationDocumentID,
                destinationEpoch: record.destinationEpoch
            )
        }
    }
}

extension RecoveryBuffer {
    struct RecoveredDraft: Equatable {
        let documentID: String
        let source: RecoveryLifetime
        let owner: RecoveryLifetime
        let digest: String
    }

    enum EpochOrigin: Equatable {
        case minted, restored
        case renewed(RecoveryLifetime)
        case unpublished(String, from: RecoveryLifetime)
        case recovered(RecoveredDraft)
    }

    /// Until the session can be published, its old key can lead straight
    /// back to the detached draft. Only this handoff gives a new untitled
    /// tab its managed recovery epoch as its document ID. Require the
    /// exact direct link and the current ledger owner on a cold restore.
    func detachedSessionEpoch(for owner: RecoveryLifetime, from source: RecoveryLifetime) -> UUID? {
        guard let epoch = UUID(uuidString: owner.epoch), RecoveryLifetimeEpoch.generation(for: owner.epoch) != nil,
              owner.documentID.utf8.elementsEqual(epoch.uuidString.utf8),
              liveEpochs[owner.epoch] == nil,
              fenceLedger.currentByDocument[documentDigest(owner.documentID)] == owner.epoch,
              let link = fenceLedger.migrations[source.fenceKey],
              link.destinationDocumentID.utf8.elementsEqual(owner.documentID.utf8),
              link.destinationEpoch == owner.epoch else { return nil }
        return epoch
    }

    /// A saved session can still name an old path after a failed rename.
    /// Neither a delayed launch nor a second restore may displace a newer
    /// owner. Keep the original path readable until the ledger commit.
    func saveRecoveredDraft(
        _ content: String, version: UInt, epoch: String,
        reservation: RecoveredDraft
    ) throws -> Bool {
        let source = reservation.source
        let owner = reservation.owner
        let id = reservation.documentID
        let current = fenceLedger.currentByDocument[documentDigest(id)]
        guard current == nil || (id.utf8.elementsEqual(source.documentID.utf8) && current == source.epoch),
              canApply(version, kind: .persist, for: id, epoch: epoch),
              let survivor = try readableLifetime(for: source),
              survivor.documentID.utf8.elementsEqual(owner.documentID.utf8), survivor.epoch == owner.epoch,
              try digest(Self.readExactUTF8(at: recoveryURL(for: owner.documentID, epoch: owner.epoch))) == reservation
              .digest
        else { return false }
        // The rename may have left this ID without a current owner. Reserve
        // the generation durably before creating its file. If publication
        // then fails, a restart rejects the orphan even in the legacy scan.
        // This actor still holds the epoch live and can retry the handoff.
        guard let generation = RecoveryLifetimeEpoch.generation(for: epoch) else { return false }
        if fenceLedger.globalHighestGeneration < generation {
            var reservation = fenceLedger
            reservation.globalHighestGeneration = generation
            try publishFenceLedger(reservation)
        }
        let url = recoveryURL(for: id, epoch: epoch)
        try DurableFileWriter.write(Data(content.utf8), to: url)
        guard try Self.readExactUTF8(at: url).isExactlyEqual(to: content),
              try authorizeLifetime(id, epoch: epoch, maySupersede: true, preceding: source)
        else { return false }
        liveEpochs[epoch] = .minted
        record(version, kind: .persist, for: id, epoch: epoch)
        activateLifetime(id, epoch: epoch)
        return true
    }

    /// The original tab was preserved after a rename had already retired
    /// its old epoch. Replace only this move's redirect, never one installed
    /// by another operation. A failed session write still finds the edit.
    package func redirectPreservedDraft(
        from source: FileDocument, via attempted: FileDocument, to preserved: FileDocument
    ) throws -> Bool {
        let id = source.id
        let previous = RecoveryLifetime(documentID: id, epoch: source.recoveryEpoch.uuidString.lowercased())
        let owner = RecoveryLifetime(documentID: id, epoch: preserved.recoveryEpoch.uuidString.lowercased())
        guard source.recoveryBuffer === self, attempted.recoveryBuffer === self, preserved.recoveryBuffer === self,
              id.utf8.elementsEqual(preserved.id.utf8), previous != owner,
              try hasRecordedSnapshot(content: preserved.text, for: id, version: preserved.mutationGeneration,
                                      epoch: preserved.recoveryEpoch),
              fenceLedger.currentByDocument[documentDigest(id)] == owner.epoch,
              let link = fenceLedger.migrations[previous.fenceKey] else { return false }
        if link.destinationDocumentID.utf8.elementsEqual(id.utf8), link.destinationEpoch == owner.epoch {
            return true
        }
        guard link.destinationDocumentID.utf8.elementsEqual(attempted.id.utf8),
              link.destinationEpoch == attempted.recoveryEpoch.uuidString.lowercased() else { return false }
        return stageMigration(from: previous, to: owner).isAbsent
    }
}
