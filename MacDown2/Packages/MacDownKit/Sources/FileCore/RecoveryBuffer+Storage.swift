import CryptoKit
import Foundation

extension RecoveryBuffer {
    func canApply(_ version: UInt?, kind: RecoveryMutation.Kind, for id: String, epoch: String?) -> Bool {
        guard let epoch else {
            guard let version, let latest = legacyMutations[id] else { return true }
            if version != latest.version {
                return version > latest.version
            }
            return kind == .remove && latest.kind == .persist
        }
        let lifetime = RecoveryLifetime(documentID: id, epoch: epoch)
        guard !isRetired(lifetime), let version else { return !isRetired(lifetime) }
        guard let latest = latestMutations[lifetime] else { return true }
        if version != latest.version {
            return version > latest.version
        }
        return kind == .remove && latest.kind == .persist
    }

    func canRemoveSource(_ id: String, version: UInt?, epoch: String?) -> Bool {
        guard let epoch else { return true }
        let lifetime = RecoveryLifetime(documentID: id, epoch: epoch)
        guard !isRetired(lifetime), let version, let latest = latestMutations[lifetime] else {
            return !isRetired(lifetime)
        }
        return version >= latest.version
    }

    func record(_ version: UInt?, kind: RecoveryMutation.Kind, for id: String, epoch: String?) {
        guard let version else { return }
        if let epoch {
            latestMutations[RecoveryLifetime(documentID: id, epoch: epoch)] = RecoveryMutation(
                version: version,
                kind: kind
            )
        } else {
            legacyMutations[id] = RecoveryMutation(version: version, kind: kind)
        }
    }

    func activateLifetime(_ id: String, epoch: String?) {
        guard let epoch else { return }
        activeLifetimes[id] = epoch
    }

    /// The fence ledger is authoritative after diagnostic `.retired` files are
    /// compacted. A lifetime already observed as old can never claim ownership
    /// again; a new lifetime may deliberately supersede the current owner.
    func authorizeLifetime(
        _ id: String, epoch: String?, maySupersede: Bool, preceding: RecoveryLifetime? = nil
    ) throws -> Bool {
        guard let epoch else { return true }
        let lifetime = RecoveryLifetime(documentID: id, epoch: epoch)
        let documentKey = documentDigest(id)
        let generation = RecoveryLifetimeEpoch.generation(for: epoch)
        var candidate = fenceLedger
        let isPreviouslySeen = isRetired(lifetime)
            || fenceLedger.knownLifetimes.contains(lifetime.fenceKey)
        if let current = fenceLedger.currentByDocument[documentKey] {
            if current == epoch {
                return true
            }
            if isPreviouslySeen {
                return false
            }
            guard maySupersede else { return false }
            if isStaleGeneration(generation, for: documentKey, epoch: epoch) {
                return false
            }
            retainLegacyRetirement(of: current, documentID: id, in: &candidate)
        } else if isPreviouslySeen {
            // No current owner is not permission to revive an old one. This
            // remains true after a restart and after diagnostic marker files
            // have been compacted; the durable ledger is the authority.
            return false
        } else if isStaleGeneration(generation, for: documentKey, epoch: epoch) {
            return false
        }
        if let preceding {
            retainLegacyRetirement(of: preceding.epoch, documentID: preceding.documentID, in: &candidate)
            candidate.migrations[preceding.fenceKey] = RecoveryMigrationRecord(
                destinationDocumentID: id, destinationEpoch: epoch
            )
        }
        candidate.currentByDocument[documentKey] = epoch
        if let generation {
            candidate.highestGenerationByDocument[documentKey] = generation
            candidate.globalHighestGeneration = max(candidate.globalHighestGeneration, generation)
            compactInactiveManagedOwnership(in: &candidate)
        } else {
            candidate.knownLifetimes.insert(lifetime.fenceKey)
        }
        // Authorisation is a durable ownership hand-off. An I/O failure must
        // leave this actor exactly as it was so the same lifetime can retry.
        try publishFenceLedger(candidate)
        return true
    }

    private func isStaleGeneration(_ generation: UInt64?, for documentKey: String, epoch: String) -> Bool {
        guard let generation else {
            // An unordered epoch cannot replace a managed lifetime for the
            // same document, even if its first write only arrived now.
            return fenceLedger.highestGenerationByDocument[documentKey] != nil
        }
        return generation <= generationFloor(forEpoch: epoch, documentKey: documentKey)
    }

    /// The generation at or below which a NON-current lifetime of this document
    /// is retired. The global high-water mark guards lifetimes the ledger has
    /// forgotten (compacted); a lifetime this process still holds live is not
    /// one of those, so only its own document's history applies to it.
    func generationFloor(forEpoch epoch: String, documentKey: String) -> UInt64 {
        let documentHighWater = fenceLedger.highestGenerationByDocument[documentKey, default: 0]
        return liveEpochs[epoch] != nil
            ? documentHighWater
            : max(documentHighWater, fenceLedger.globalHighestGeneration)
    }

    func canMigrate(to id: String, epoch: String?, returningFrom sources: [RecoveryLifetime]) -> Bool {
        guard let epoch else { return true }
        guard !isRetired(RecoveryLifetime(documentID: id, epoch: epoch)) else { return false }
        let current = fenceLedger.currentByDocument[documentDigest(id)]
        for owner in Set([activeLifetimes[id], current].compactMap(\.self)) where owner != epoch {
            // A → B → A before publication can still have A as the
            // recorded owner. Permit only that clean, empty predecessor.
            let prior = RecoveryLifetime(documentID: id, epoch: owner)
            guard sources.contains(prior), isEmptyPredecessor(prior) else { return false }
        }
        return true
    }

    func destinationAlreadyContains(
        _ content: String,
        at url: URL,
        for id: String,
        version: UInt?,
        epoch: String?
    ) -> Bool {
        guard let version, let epoch,
              latestMutations[RecoveryLifetime(documentID: id, epoch: epoch)] == RecoveryMutation(
                  version: version,
                  kind: .persist
              ),
              let stored = try? Self.readExactUTF8(at: url)
        else { return false }
        return stored.isExactlyEqual(to: content)
    }

    func recoveryURL(for id: String, epoch: String?) -> URL {
        let suffix = epoch.map { ".\($0)" } ?? ""
        return recoveryDirectory.appendingPathComponent("\(documentDigest(id))\(suffix).recovery.md")
    }

    func legacyRecoveryURL(for id: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let legacy = String(id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        return recoveryDirectory.appendingPathComponent("\(legacy).recovery.md")
    }

    func retiredURL(for lifetime: RecoveryLifetime) -> URL {
        recoveryDirectory.appendingPathComponent(
            "\(documentDigest(lifetime.documentID)).\(lifetime.epoch).retired"
        )
    }

    /// Records the migration before deleting its source. The ledger write is
    /// atomic, so a fresh process can recover the destination if it starts
    /// after source removal but before source retirement is fenced.
    func stageMigration(
        from source: RecoveryLifetime,
        to destination: RecoveryLifetime
    ) -> RecoveryCleanupResult {
        let record = RecoveryMigrationRecord(
            destinationDocumentID: destination.documentID,
            destinationEpoch: destination.epoch
        )
        if fenceLedger.migrations[source.fenceKey] == record {
            return .alreadyAbsent
        }
        do {
            var candidate = fenceLedger
            candidate.migrations[source.fenceKey] = record
            try publishFenceLedger(candidate)
            return .removed
        } catch {
            return .failed(.markerWriteFailed(recoveryFenceURL, errorCode(error)))
        }
    }

    func finishMigration(
        _ source: RecoveryLifetime,
        destination: RecoveryLifetime
    ) -> RecoveryCleanupResult {
        guard let record = fenceLedger.migrations[source.fenceKey] else { return .alreadyAbsent }
        guard record == RecoveryMigrationRecord(
            destinationDocumentID: destination.documentID,
            destinationEpoch: destination.epoch
        ) else {
            return .failed(.verificationFailed(recoveryFenceURL))
        }
        // A restarted session can acknowledge a same-file handoff before
        // the originating workspace gets a chance to retire its snapshot.
        // Keep the redirect for retry if deleting that exact old file fails.
        if source.documentID.utf8.elementsEqual(destination.documentID.utf8) {
            guard source.epoch != destination.epoch, isRetired(source) else {
                return .failed(.verificationFailed(recoveryFenceURL))
            }
            let cleanup = removeRecoveryFile(at: recoveryURL(for: source.documentID, epoch: source.epoch))
            guard cleanup.isAbsent else { return cleanup }
        }
        do {
            var candidate = fenceLedger
            candidate.migrations.removeValue(forKey: source.fenceKey)
            try publishFenceLedger(candidate)
            return .removed
        } catch {
            return .failed(.markerWriteFailed(recoveryFenceURL, errorCode(error)))
        }
    }

    var recoveryFenceURL: URL {
        recoveryDirectory.appendingPathComponent("recovery-fences.json")
    }

    /// Ask after a write or cleanup failed. A committed retirement rejects
    /// all later writes even if the diagnostic marker or file removal failed.
    /// If loading the ledger itself failed we cannot infer retirement.
    public func isRetired(for documentID: String, epoch: UUID) -> Bool {
        guard hasLoadedFenceLedger else { return false }
        return isRetired(RecoveryLifetime(documentID: documentID, epoch: epoch.uuidString.lowercased()))
    }

    func isRetired(_ lifetime: RecoveryLifetime) -> Bool {
        if let generation = RecoveryLifetimeEpoch.generation(for: lifetime.epoch) {
            let documentKey = documentDigest(lifetime.documentID)
            let current = fenceLedger.currentByDocument[documentKey]
            let highest = generationFloor(forEpoch: lifetime.epoch, documentKey: documentKey)
            return current != lifetime.epoch && generation <= highest
        }
        return fenceLedger.retired.contains(lifetime.fenceKey)
            || retiredLifetimes.contains(lifetime)
            || FileManager.default.fileExists(atPath: retiredURL(for: lifetime).path)
    }

    func skipLegacyCandidate(_ url: URL, documentID: String) -> Bool {
        let name = url.deletingPathExtension().deletingPathExtension().lastPathComponent
        let components = name.split(separator: ".", maxSplits: 1)
        guard components.count == 2 else { return false }
        let epoch = String(components[1])
        if case .renewed = liveEpochs[epoch] {
            return true
        }
        if case .recovered = liveEpochs[epoch] {
            return true
        }
        // A same-file successor can be fully written before its ledger
        // handoff. A legacy lookup must not pick it by date over the owner.
        if RecoveryLifetimeEpoch.generation(for: epoch) != nil,
           let owner = fenceLedger.currentByDocument[documentDigest(documentID)], owner != epoch {
            return true
        }
        return isRetired(RecoveryLifetime(documentID: documentID, epoch: epoch))
    }

    /// Physical marker files are diagnostics and remain globally bounded. The
    /// ledger is a single persistent file containing the authoritative fences.
    func compactMarkers() {
        while markerOrder.count > Self.markerLimit {
            let oldest = markerOrder.removeFirst()
            retiredLifetimes.remove(oldest)
            _ = removeDiagnosticMarker(at: retiredURL(for: oldest))
        }
        compactPhysicalMarkersGlobally()
    }

    /// Legacy UUIDs did not carry an exact generation. Preserve their exact
    /// retirement entries while migrating old records; all new FileDocument
    /// epochs use the bounded per-document generation protocol above.
    func retainLegacyRetirement(
        of epoch: String,
        documentID: String,
        in ledger: inout RecoveryFenceLedger
    ) {
        guard RecoveryLifetimeEpoch.generation(for: epoch) == nil else { return }
        ledger.retired.insert(RecoveryLifetime(documentID: documentID, epoch: epoch).fenceKey)
    }

    func removeRecoveryFile(at url: URL, sourceRemoval: Bool = false) -> RecoveryCleanupResult {
        do {
            try hooks?.beforeRecoveryRemoval?(url)
            if sourceRemoval {
                try hooks?.beforeSourceRemoval?(url)
            }
            try FileManager.default.removeItem(at: url)
            guard !FileManager.default.fileExists(atPath: url.path) else {
                return .failed(.removalFailed(url, Int(EIO)))
            }
            if sourceRemoval {
                try hooks?.afterSourceRemoval?(url)
            }
            return .removed
        } catch {
            let nsError = error as NSError
            if nsError.code == NSFileNoSuchFileError {
                return .alreadyAbsent
            }
            return .failed(.removalFailed(url, errorCode(error)))
        }
    }

    func removeDiagnosticMarker(at url: URL) -> RecoveryCleanupResult {
        do {
            try FileManager.default.removeItem(at: url)
            return .removed
        } catch {
            let nsError = error as NSError
            if nsError.code == NSFileNoSuchFileError {
                return .alreadyAbsent
            }
            return .failed(.removalFailed(url, errorCode(error)))
        }
    }

    func loadFenceLedgerIfNeeded() throws {
        guard !hasLoadedFenceLedger else { return }
        var candidate = RecoveryFenceLedger()
        var hasPersistedLedger = try Self.recoveryItemExists(recoveryFenceURL)
        if hasPersistedLedger {
            let data = try Data(contentsOf: recoveryFenceURL)
            do {
                candidate = try JSONDecoder().decode(RecoveryFenceLedger.self, from: data)
                migrateLegacyFenceLedger(&candidate)
            } catch is DecodingError {
                // A zero-length or garbled ledger (a crash or power loss mid-write) used to make every open and
                // every new document fail until it was deleted by hand. Keep it for inspection and start empty.
                try quarantineCorruptFenceLedger()
                candidate = RecoveryFenceLedger()
                hasPersistedLedger = false
            }
        }
        // Repair the global floor before either publishing it in memory or
        // writing it back. Publishing first made a failed repair look durable
        // to this actor while a fresh process still loaded the stale floor.
        let repairedHighWater = max(
            candidate.globalHighestGeneration,
            candidate.highestGenerationByDocument.values.max() ?? 0
        )
        candidate.globalHighestGeneration = repairedHighWater
        if hasPersistedLedger {
            try persistFenceLedger(candidate)
        }
        fenceLedger = candidate
        RecoveryLifetimeEpoch.observe(highWater: candidate.globalHighestGeneration)
        // Publish this flag last. A failed decode or atomic write leaves the
        // actor retryable rather than permanently operating on partial state.
        hasLoadedFenceLedger = true
        compactPhysicalMarkersGlobally()
    }

    private func quarantineCorruptFenceLedger() throws {
        let quarantine = recoveryFenceURL.appendingPathExtension("corrupt")
        try? FileManager.default.removeItem(at: quarantine)
        try FileManager.default.moveItem(at: recoveryFenceURL, to: quarantine)
    }

    func publishFenceLedger(_ candidate: RecoveryFenceLedger) throws {
        try persistFenceLedger(candidate)
        fenceLedger = candidate
    }

    func persistFenceLedger(_ ledger: RecoveryFenceLedger) throws {
        try FileManager.default.createDirectory(at: recoveryDirectory, withIntermediateDirectories: true)
        try hooks?.beforeMarkerWrite?(recoveryFenceURL)
        let data = try JSONEncoder().encode(ledger)
        try DurableFileWriter.write(data, to: recoveryFenceURL)
    }

    /// Current owners cannot be compacted, but inactive managed ownership is
    /// safely represented by the global floor. Keep only a bounded diagnostic
    /// sample of per-document high-water entries so sequential distinct files
    /// do not grow the ledger without limit.
    private func compactInactiveManagedOwnership(in ledger: inout RecoveryFenceLedger) {
        let inactive = ledger.highestGenerationByDocument.keys
            .filter { ledger.currentByDocument[$0] == nil }
            .sorted()
        let permittedInactive = max(0, Self.markerLimit - ledger.currentByDocument.count)
        guard inactive.count > permittedInactive else { return }
        for documentKey in inactive.prefix(inactive.count - permittedInactive) {
            ledger.highestGenerationByDocument.removeValue(forKey: documentKey)
        }
    }
}
