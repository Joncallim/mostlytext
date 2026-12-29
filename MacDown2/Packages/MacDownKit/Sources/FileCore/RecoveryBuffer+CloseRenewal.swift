import Foundation

extension RecoveryBuffer {
    /// Retirement is already durable, but cleanup failed. The canonical
    /// session cannot move off the retired key until its owner retries.
    /// A retained clean tab must not create a draft merely by staying open.
    package func reserveCloseSuccessor(of source: FileDocument) throws -> UUID {
        try loadFenceLedgerIfNeeded()
        let previous = RecoveryLifetime(documentID: source.id, epoch: source.recoveryEpoch.uuidString.lowercased())
        guard source.recoveryBuffer === self, canRenew(previous) else {
            throw RecoveryBufferError.verificationFailed(recoveryFenceURL)
        }
        RecoveryLifetimeEpoch.observe(highWater: fenceLedger.globalHighestGeneration)
        let next = try mintRecoveryEpoch()
        liveEpochs[next.uuidString.lowercased()] = .renewed(previous)
        return next
    }

    /// A writer or tab switch can invalidate the handoff while the actor
    /// mints a successor. Only an unpublished reservation may be withdrawn.
    package func cancelCloseReservation(_ epoch: UUID, for source: FileDocument) {
        let key = epoch.uuidString.lowercased()
        let previous = RecoveryLifetime(documentID: source.id, epoch: source.recoveryEpoch.uuidString.lowercased())
        guard source.recoveryBuffer === self, liveEpochs[key] == .renewed(previous) else { return }
        liveEpochs.removeValue(forKey: key)
    }

    /// Only the first draft needs a redirect from the last published key.
    /// A refusal leaves the reservation in place. A file by itself is not
    /// proof that the old session can reach the draft.
    func saveRenewedDraft(
        _ content: String, id: String, version: UInt, epoch: String, from previous: RecoveryLifetime
    ) throws -> Bool {
        guard previous.documentID.utf8.elementsEqual(id.utf8), canRenew(previous),
              let generation = RecoveryLifetimeEpoch.generation(for: epoch),
              generation > (RecoveryLifetimeEpoch.generation(for: previous.epoch) ?? 0),
              canApply(version, kind: .persist, for: id, epoch: epoch)
        else { return false }
        let url = recoveryURL(for: id, epoch: epoch)
        try DurableFileWriter.write(Data(content.utf8), to: url)
        guard try Self.readExactUTF8(at: url).isExactlyEqual(to: content),
              try authorizeLifetime(id, epoch: epoch, maySupersede: true, preceding: previous)
        else { return false }
        liveEpochs[epoch] = .minted
        record(version, kind: .persist, for: id, epoch: epoch)
        activateLifetime(id, epoch: epoch)
        return true
    }

    func canRenew(_ previous: RecoveryLifetime) -> Bool {
        guard isRetired(previous), fenceLedger.migrations[previous.fenceKey] == nil else { return false }
        let id = previous.documentID
        guard let owner = fenceLedger.currentByDocument[documentDigest(id)] else { return true }
        // A prior launch may have saved this file, removed its clean
        // draft and retained the ledger owner. Finder can then open it
        // under a fresh epoch. Never overwrite a draft or a redirect.
        let old = RecoveryLifetime(documentID: id, epoch: owner)
        guard let oldGeneration = RecoveryLifetimeEpoch.generation(for: owner),
              let closedGeneration = RecoveryLifetimeEpoch.generation(for: previous.epoch),
              oldGeneration < closedGeneration, activeLifetimes[id] == nil,
              liveEpochs[owner] == nil || liveEpochs[owner] == .restored,
              latestMutations[old] == nil, fenceLedger.migrations[old.fenceKey] == nil,
              !fenceLedger.migrations.values.contains(where: { $0.destinationEpoch == owner })
        else { return false }
        return (try? Self.recoveryItemExists(recoveryURL(for: id, epoch: owner))) == false
    }
}
