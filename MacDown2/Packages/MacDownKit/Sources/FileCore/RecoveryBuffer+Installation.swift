import Foundation
import JSONSupport

public extension RecoveryBuffer {
    /// A pre-epoch session normally reads the most recent eligible record.
    /// Relocation, however, writes and removes the exact unversioned file.
    /// Never let a dated UUID or a lossy legacy alias stand in for that path.
    func installationUsesDirectKey(for id: String) throws -> Bool {
        try loadFenceLedgerIfNeeded()
        guard let selected = try recoveryURLToLoad(for: id, epoch: nil) else { return true }
        return matchesInstallationName(selected, expected: recoveryURL(for: id, epoch: nil))
    }

    /// Directory enumeration returns the stored parent spelling even if
    /// this installation was opened through a case alias. Require the
    /// exact owned filename and the same directory, never a folded key.
    private func matchesInstallationName(_ selected: URL, expected: URL) -> Bool {
        guard selected.lastPathComponent.utf8.elementsEqual(expected.lastPathComponent.utf8) else { return false }
        if selected == expected {
            return true
        }
        guard let candidate = PhysicalFileIdentity(url: selected.deletingLastPathComponent()).fileObjectID,
              let parent = PhysicalFileIdentity(url: recoveryDirectory).fileObjectID else { return false }
        return candidate == parent
    }

    /// Consult the immutable Source copy without opening or repairing its
    /// ledger. Only a pre-epoch move can leave no redirect on interruption.
    func preservedInstallationDraft(for id: String) throws -> String? {
        guard try Self.recoveryItemExists(recoveryDirectory, directory: true) else { return nil }
        let path = recoveryURL(for: id, epoch: nil)
        guard try Self.recoveryItemExists(path) else { return nil }
        return try Self.readExactUTF8(at: path)
    }

    /// A version-one session can still restore a UUID payload. Confirm
    /// the same unique owner in the two verified copies before using it.
    /// If removing the unversioned record exposed an older UUID, only
    /// the newer, preserved unversioned bytes can prove an interrupted move.
    func installationEpochCopy(for id: String, preserved: URL) throws -> (text: String, moved: String?)? {
        try loadFenceLedgerIfNeeded()
        let direct = recoveryURL(for: id, epoch: nil)
        guard try Self.recoveryItemExists(preserved, directory: true),
              let selected = try recoveryURLToLoad(for: id, epoch: nil) else { return nil }
        let prefix = documentDigest(id) + "."
        let suffix = ".recovery.md"
        let name = selected.lastPathComponent
        guard name.hasPrefix(prefix), name.hasSuffix(suffix),
              let epoch = UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count))),
              matchesInstallationName(selected, expected: recoveryURL(for: id, epoch: epochIdentifier(epoch)))
        else { return nil }

        let saved = preserved.appendingPathComponent(name)
        for directory in [recoveryDirectory, preserved] {
            let candidates = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter {
                $0.hasPrefix(prefix) && $0.hasSuffix(suffix)
                    && UUID(uuidString: String($0.dropFirst(prefix.count).dropLast(suffix.count))) != nil
            }
            guard candidates == [name] else { return nil }
        }
        guard try Self.recoveryItemExists(saved), try Self.recoveryItemExists(selected) else { return nil }
        let text = try Self.readExactUTF8(at: selected)
        guard try Self.readExactUTF8(at: saved).utf8.elementsEqual(text.utf8) else { return nil }

        return try Self.checkPreservedOrder(text, saved: saved, direct: direct)
    }

    private static func checkPreservedOrder(_ text: String, saved: URL, direct: URL) throws
        -> (text: String, moved: String?)? {
        let unversioned = saved.deletingLastPathComponent().appendingPathComponent(direct.lastPathComponent)
        let hasDirect = try Self.recoveryItemExists(direct)
        guard try Self.recoveryItemExists(unversioned) else { return hasDirect ? nil : (text, nil) }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let original = try saved.resourceValues(forKeys: keys).contentModificationDate,
              let other = try unversioned.resourceValues(forKeys: keys).contentModificationDate else { return nil }
        let legacy = try Self.readExactUTF8(at: unversioned)
        if hasDirect {
            // A newer UUID wins on both sides. Leave the older payload
            // alone and copy only the independently verified selection.
            guard original > other, try Self.readExactUTF8(at: direct).utf8.elementsEqual(legacy.utf8) else {
                return nil
            }
            return (text, nil)
        }
        guard other > original else { return nil }
        return (text, legacy)
    }

    /// A UUID selected by a pre-epoch session must remain intact. Write
    /// only a new unversioned destination and never remove a fallback path.
    func copyInstallationEpoch(_ text: String, to destination: String) throws -> Bool {
        try loadFenceLedgerIfNeeded()
        guard try recoveryURLToLoad(for: destination, epoch: nil) == nil else { return false }
        return writeMigrationDestination(text, id: destination, version: nil, epoch: nil) == nil
    }

    /// Never initialize an older recovery owner by ignoring a future ledger
    /// member. This read-only check does not quarantine, repair or rewrite it.
    static func admitsInstallationLedger(_ data: Data) -> Bool {
        guard data.count <= 16 * 1024 * 1024, let text = String(data: data, encoding: .utf8),
              case let .valid(original) = JSONParser.parse(text), case .object = original.value,
              let ledger = try? JSONDecoder().decode(RecoveryFenceLedger.self, from: data),
              let encoded = try? JSONEncoder().encode(ledger), let json = String(data: encoded, encoding: .utf8),
              case let .valid(after) = JSONParser.parse(json) else { return false }
        guard retainsMembers(original, after: after) else { return false }
        for record in ledger.consumedLegacy.values {
            guard !record.fileName.contains("/"), record.fileName != ".", record.fileName != "..",
                  !record.fileName.utf8.contains(0) else { return false }
        }
        for key in ledger.migrations.keys {
            var visited: Set<String> = []
            var current = key
            while let next = ledger.migrations[current] {
                guard visited.insert(current).inserted, visited.count <= 1024 else { return false }
                current = RecoveryLifetime(documentID: next.destinationDocumentID, epoch: next.destinationEpoch)
                    .fenceKey
            }
        }
        return true
    }

    private static func retainsMembers(_ before: JSONNode, after: JSONNode) -> Bool {
        switch (before.value, after.value) {
        case let (.object(left), .object(right)):
            let fields = Dictionary(uniqueKeysWithValues: right.map { (Array($0.key.utf8), $0.value) })
            return left.allSatisfy { field in
                guard let value = fields[Array(field.key.utf8)] else { return false }
                return retainsMembers(field.value, after: value)
            }
        case let (.array(left), .array(right)):
            // Ledger sets can reorder when encoded; their members are scalar.
            guard left.count == right.count else { return false }
            return !left.contains {
                if case .object = $0.value {
                    return true
                }; return false
            }
        case (.object, _), (.array, _): return false
        default: return true
        }
    }
}
