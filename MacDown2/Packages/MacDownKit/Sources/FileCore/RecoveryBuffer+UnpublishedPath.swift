import Foundation

extension RecoveryBuffer {
    /// A clean successor has no draft yet. Remember only the two lifetimes
    /// until the host confirms its session or the first edit creates a
    /// durable redirect. A prepared but abandoned URL never moves any data.
    func rememberUnpublishedPath(_ destination: FileDocument, from source: FileDocument) {
        let next = destination.recoveryEpoch.uuidString.lowercased()
        guard destination.recoveryBuffer === self, source.recoveryBuffer === self,
              source.id != destination.id, destination.state == .clean,
              source.recoveryEpoch != destination.recoveryEpoch, liveEpochs[next] == .minted
        else { return }
        let prior = RecoveryLifetime(documentID: source.id, epoch: source.recoveryEpoch.uuidString.lowercased())
        liveEpochs[next] = .unpublished(destination.id, from: prior)
    }

    /// A restart loses the in-memory removal. The exact adopted ledger
    /// owner and a verified absence can still establish a clean move.
    func isEmptyPredecessor(_ lifetime: RecoveryLifetime) -> Bool {
        let id = lifetime.documentID
        let epoch = lifetime.epoch
        let current = fenceLedger.currentByDocument[documentDigest(id)]
        let active = activeLifetimes[id]
        guard liveEpochs[epoch] != nil, current == epoch || active == epoch,
              current == nil || current == epoch, active == nil || active == epoch,
              latestMutations[lifetime]?.kind != .persist,
              fenceLedger.migrations[lifetime.fenceKey] == nil else { return false }
        return (try? Self.recoveryItemExists(recoveryURL(for: id, epoch: epoch))) == false
    }

    func prepareRename(_ source: FileDocument, to url: URL) throws -> FileDocument {
        let destination = try source.renamed(to: url, recoveryEpoch: mintRecoveryEpoch())
        rememberUnpublishedPath(destination, from: source)
        return destination
    }

    package func prepareCleanSaveAs(_ destination: FileDocument, from source: FileDocument) -> RecoveryCleanupResult {
        let result = removeWithOutcome(for: destination.id, version: destination.mutationGeneration,
                                       epoch: destination.recoveryEpoch)
        if result.isAbsent {
            rememberUnpublishedPath(destination, from: source)
        }
        return result
    }

    func unpublishedSource(for destination: RecoveryLifetime) -> RecoveryLifetime? {
        guard case let .unpublished(id, source) = liveEpochs[destination.epoch],
              destination.documentID.utf8.elementsEqual(id.utf8) else { return nil }
        return source
    }

    func confirmPath(from source: RecoveryLifetime, to destination: RecoveryLifetime) {
        guard unpublishedSource(for: destination) == source else { return }
        liveEpochs[destination.epoch] = .minted
    }

    /// Destination bytes alone cannot satisfy a failed handoff. Throw
    /// rather than letting a duplicate-write check accept an orphan.
    func saveFirstDraft(_ text: String, version: UInt, at destination: RecoveryLifetime,
                        from source: RecoveryLifetime) throws {
        guard let prior = UUID(uuidString: source.epoch), let next = UUID(uuidString: destination.epoch)
        else { throw RecoveryBufferError.verificationFailed(recoveryFenceURL) }
        let result = migrateWithOutcome(
            from: source.documentID, to: destination.documentID, content: text, version: version,
            sourceEpoch: prior, destinationEpoch: next
        )
        switch result {
        case .migrated: return
        case let .failed(error), let .sourceRetained(.failed(error)): throw error
        default: throw RecoveryBufferError.verificationFailed(recoveryFenceURL)
        }
    }

    /// Several clean moves may have occurred since the last verified
    /// session. Check all outstanding predecessors before writing, oldest
    /// first, so a partial failure leaves the rest of the chain retryable.
    func outstandingSources(
        from source: RecoveryLifetime, to destination: RecoveryLifetime, version: UInt?
    ) -> [RecoveryLifetime]? {
        let expected = RecoveryMigrationRecord(
            destinationDocumentID: destination.documentID, destinationEpoch: destination.epoch
        )
        var visited = Set([destination])
        var sources: [RecoveryLifetime] = []
        var cursor: RecoveryLifetime? = source
        while let old = cursor {
            guard visited.insert(old).inserted else { return nil }
            let link = fenceLedger.migrations[old.fenceKey]
            // The old path may now belong to a newer epoch. Only the
            // earlier exact session key may forward to this destination.
            let priorIsSafe = isRetired(old) || canRemoveSource(old.documentID, version: version, epoch: old.epoch)
            guard link == expected || (link == nil && priorIsSafe) else { return nil }
            sources.append(old)
            cursor = unpublishedSource(for: old)
        }
        return sources.reversed()
    }

    func migrateUnpublishedPaths(
        _ text: String, version: UInt?, from source: RecoveryLifetime, to destination: RecoveryLifetime
    ) -> RecoveryMigrationOutcome? {
        let previous = unpublishedSource(for: destination)
        guard previous != nil || unpublishedSource(for: source) != nil else { return nil }
        guard previous == nil || previous == source,
              let sources = outstandingSources(from: source, to: destination, version: version)
        else { return .rejected }
        if let failure = writeMigrationDestination(
            text, id: destination.documentID, version: version, epoch: destination.epoch, returningFrom: sources
        ) {
            return failure
        }
        for old in sources {
            let result = retireMigrationSource(
                old.documentID, version: version, epoch: old.epoch,
                destinationID: destination.documentID, destinationEpoch: destination.epoch
            )
            guard result.isComplete else { return result }
        }
        confirmPath(from: source, to: destination)
        return .migrated
    }
}
