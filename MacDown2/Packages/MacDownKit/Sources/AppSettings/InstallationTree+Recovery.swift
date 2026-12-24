import Darwin
import Foundation

extension InstallationTreeEntry {
    /// Match the candidates considered by RecoveryBuffer when there
    /// is no epoch in the session. Sanitized paths, backup suffixes and
    /// nested copies do not compete with the digest or its UUIDs.
    var recoveryFamily: Substring? {
        let suffix = ".recovery.md"
        guard recoveryTimestamp != nil else { return nil }
        let parts = path.split(separator: "/")
        guard parts.count == 2 else { return nil }
        let stem = parts[1].dropLast(suffix.count)
        let digest = stem.prefix(while: { $0 != "." })
        guard digest.utf8.count == 64,
              digest.utf8.allSatisfy({ (48 ... 57).contains($0) || (97 ... 102).contains($0) }) else { return nil }
        if stem != digest, UUID(uuidString: String(stem.dropFirst(digest.count + 1))) == nil {
            return nil
        }
        // Distinct directories can coexist on a case-sensitive volume.
        return path.prefix(parts[0].count + 1 + digest.count)
    }
}

extension InstallationTree {
    /// A crash may leave the file and preference transaction complete
    /// but the session handoff pending. Check the original competitors
    /// without replaying writes or comparing unrelated working files.
    func checkPendingDrafts(_ record: InstallationMigrationRecord, beneath root: Int32) throws {
        let plan = record.trees[record.adoptsDevelopment ? 0 : 2]
        let groups = Dictionary(grouping: plan.entries, by: \.recoveryFamily)
        for (family, entries) in groups where family != nil && entries.count > 1 {
            for role in [record.adoptsDevelopment ? "Source" : "Current", "State"] {
                let dates = try entries.compactMap { entry in
                    try pendingDates(entry, beneath: root, role: role)
                }
                guard DraftDates.sameOrder(dates) else { throw LegacyMigrationFailure.changedStorage }
            }
        }
    }

    private func pendingDates(_ entry: InstallationTreeEntry, beneath root: Int32, role: String) throws -> DraftDates? {
        let parts = try components(entry.path)
        let parent = try openParent(
            root,
            components: [InstallationMigration.generation, role] + Array(parts.dropLast())
        )
        defer { Darwin.close(parent) }
        let file = try openat(parent, last(parts), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        // The recovery owner may already have moved a working record.
        // It verifies the redirect and destination before publishing paths.
        if file < 0, errno == ENOENT, role == "State" {
            return nil
        }
        guard file >= 0 else { throw LegacyMigrationFailure.changedStorage }
        defer { Darwin.close(file) }
        try storage.validate(file, kind: S_IFREG, mode: 0o600)
        let copy = try info(file, kind: S_IFREG)
        guard let planned = entry.recoveryTimestamp,
              try LegacyEditorJournalPlan.digest(read(file)) == entry.digest,
              try info(file, kind: S_IFREG) == copy else { throw LegacyMigrationFailure.changedStorage }
        return DraftDates(planned: planned, observed: copy)
    }

    /// The original installer published byte-verified files with fresh
    /// dates. Resume those copies only if any eligible subset of a
    /// document's drafts would still pick the same newest record.
    struct DraftDates {
        let planned: timespec
        let observed: InstallationFileIdentity

        var exact: Bool {
            observed.modified == planned.tv_sec && observed.modifiedNanos == planned.tv_nsec
        }

        private var original: Date {
            Date(timeIntervalSince1970: Double(planned.tv_sec) + Double(planned.tv_nsec) / 1_000_000_000)
        }

        private var copy: Date {
            Date(timeIntervalSince1970: Double(observed.modified) + Double(observed.modifiedNanos) / 1_000_000_000)
        }

        static func sameOrder(_ family: [Self]) -> Bool {
            guard family.count > 1, !family.allSatisfy(\.exact) else { return true }
            let ordered = family.sorted { $0.original < $1.original }
            return zip(ordered, ordered.dropFirst()).allSatisfy { earlier, later in
                earlier.original < later.original && earlier.copy < later.copy
            }
        }
    }
}
