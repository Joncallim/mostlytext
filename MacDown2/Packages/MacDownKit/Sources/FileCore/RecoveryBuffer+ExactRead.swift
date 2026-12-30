import Darwin
import Foundation

extension RecoveryBuffer {
    /// Only a missing name is evidence of absence. fileExists also returns
    /// false when a parent directory is temporarily inaccessible.
    static func recoveryItemExists(_ url: URL, directory: Bool = false) throws -> Bool {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            if code == .ENOENT {
                return false
            }
            throw POSIXError(code)
        }
        guard info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG) else {
            throw CocoaError(.fileReadUnknown)
        }
        return true
    }

    /// Reads a recovery artifact as exactly the UTF-8 text that was written.
    ///
    /// `String(contentsOf:encoding: .utf8)` (and `String(data:encoding:)`)
    /// strip a leading `EF BB BF` as if it were a byte-order mark, which would
    /// silently delete a U+FEFF the user actually authored (#183 F11). Recovery
    /// files never carry a transport BOM — the writer encodes with
    /// `String.utf8` — so the bytes are decoded verbatim and rejected if they
    /// are not valid UTF-8.
    static func readExactUTF8(at url: URL) throws -> String {
        let data = try FileStore().readStableBytes(from: url).data
        guard let text = String(validating: data, as: UTF8.self) else {
            throw CocoaError(.fileReadInapplicableStringEncoding, userInfo: [NSURLErrorKey: url])
        }
        return text
    }

    func recoveryURLToLoad(for id: String, epoch: String?) throws -> URL? {
        if let epoch {
            let start = RecoveryLifetime(documentID: id, epoch: epoch)
            guard let owner = try readableLifetime(for: start) else { return nil }
            return recoveryURL(for: owner.documentID, epoch: owner.epoch)
        }
        let prefix = "\(documentDigest(id))."
        guard try Self.recoveryItemExists(recoveryDirectory, directory: true) else { return nil }
        let urls = try FileManager.default.contentsOfDirectory(
            at: recoveryDirectory, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        let current = try urls
            .filter { Self.matchesRecoveryName($0.lastPathComponent, prefix: prefix) }
            .filter { !skipLegacyCandidate($0, documentID: id) }
            .max {
                try $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
                    < $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
            }
        if let current {
            return current
        }
        let legacy = legacyRecoveryURL(for: id)
        // Preserve the exact URL spelling that legacy promotion records.
        // An old sanitized ID may never have fit in one path component.
        do {
            return try Self.recoveryItemExists(legacy) ? legacy : nil
        } catch let error as POSIXError where error.code == .ENAMETOOLONG {
            return nil
        }
    }

    /// A Finder copy, editor backup or unrelated Markdown file is never a
    /// draft, even when it shares the digest prefix and is newer.
    private static func matchesRecoveryName(_ name: String, prefix: String) -> Bool {
        guard name.hasPrefix(prefix) else { return false }
        let suffix = name.dropFirst(prefix.count)
        if suffix == "recovery.md" {
            return true
        }
        let ending = ".recovery.md"
        guard suffix.hasSuffix(ending) else { return false }
        let epoch = String(suffix.dropLast(ending.count))
        return UUID(uuidString: epoch) != nil
    }

    /// Follows durable migration redirects until it finds the surviving
    /// recovery artifact. A rename rollback may stage A -> B -> C before a
    /// session can publish C, so one redirect hop is not sufficient after a
    /// restart. `visited` makes corrupt/cyclic ledgers fail closed.
    func readableLifetime(
        for lifetime: RecoveryLifetime,
        visited: Set<RecoveryLifetime> = []
    ) throws -> RecoveryLifetime? {
        guard !visited.contains(lifetime) else { throw CocoaError(.fileReadCorruptFile) }
        if case .renewed = liveEpochs[lifetime.epoch] {
            return nil
        }
        if case .recovered = liveEpochs[lifetime.epoch] {
            return nil
        }
        let url = recoveryURL(for: lifetime.documentID, epoch: lifetime.epoch)
        if !isRetired(lifetime), try Self.recoveryItemExists(url) {
            return lifetime
        }
        guard let record = fenceLedger.migrations[lifetime.fenceKey] else { return nil }
        var nextVisited = visited
        nextVisited.insert(lifetime)
        return try readableLifetime(
            for: RecoveryLifetime(
                documentID: record.destinationDocumentID,
                epoch: record.destinationEpoch
            ),
            visited: nextVisited
        )
    }
}
