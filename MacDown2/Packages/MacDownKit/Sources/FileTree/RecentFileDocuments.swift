import Darwin
import FileCore
import Foundation
import Observation

/// Recent files keep a lexical display path and an identity-bound bookmark.
/// A folder rename can change the display path without changing the file.
@MainActor @Observable
public final class RecentFileDocuments {
    /// Identifies the recorded file object itself, so an unrelated file that
    /// later appears at the old path is never mistaken for it (#183 F21). An
    /// inode plus creation time is stable across launches, unlike the volume
    /// and file-resource identifiers used for in-session equivalence.
    private struct Fingerprint: Codable, Equatable {
        let inode: UInt64
        let created: TimeInterval?

        init?(of url: URL) {
            var info = stat()
            guard stat(url.path, &info) == 0 else { return nil }
            inode = UInt64(info.st_ino)
            let values = try? url.resourceValues(forKeys: [.creationDateKey])
            created = values?.creationDate?.timeIntervalSince1970
        }
    }

    private struct Unpacked {
        let bookmark: Data
        let lexicalURL: URL?
        let fingerprint: Fingerprint?
    }

    private struct StoredDocument: Codable {
        let bookmark: Data
        let lexicalURL: URL
        let fingerprint: Fingerprint?
    }

    public private(set) var documents: [URL] = []
    public var unresolvedBookmarkCount: Int {
        unresolved.count
    }

    private let preferences: FileTreePreferences
    private var bookmarks: [Data] = []
    private var unresolved: [Data] = []
    // Device IDs are session-specific. Bind them only to records whose
    // persistent fingerprint was checked, without changing the stored format.
    @ObservationIgnored private var knownObjects: [Data: RecentWriteHistory] = [:]
    public let preservesUnavailableBookmarks: Bool

    public init(preferences: FileTreePreferences, preservesUnavailableBookmarks: Bool = false) {
        self.preservesUnavailableBookmarks = preservesUnavailableBookmarks
        self.preferences = preferences
        reload()
    }

    public func record(_ url: URL) {
        guard let current = SelectedFileIdentity(url: url) else { return }
        record(url, requiring: current.fileObjectID)
    }

    /// An already-open window can outlive the file at its original URL.
    public func record(_ url: URL, loaded: FileRevision?) {
        guard let identity = loaded?.fileObjectID else { return }
        record(url, requiring: identity)
    }

    private func record(_ url: URL, requiring identity: PhysicalFileIdentity.FileObjectID) {
        let standardized = url.standardizedFileURL
        guard let data = boundBookmark(for: standardized, requiring: identity) else { return }
        // A legacy bookmark has no identity to compare against a reused path.
        // Retire it only after the user deliberately opens that file again.
        unresolved.removeAll { matchesExplicitlyOpenedFile($0, standardized) }
        var updated = zip(documents, bookmarks).filter { $0.0 != standardized && !PhysicalFileIdentity.matches(
            $0.0,
            standardized
        ) }
        updated.insert((standardized, data), at: 0)
        updated = Array(updated.prefix(10))
        documents = updated.map(\.0)
        bookmarks = updated.map(\.1)
        save()
        // A resolved bookmark alone does not establish that a sibling still exists.
        pruneMissingFiles()
    }

    /// Both ends matter. A different file may have occupied this path
    /// before the write, or arrived while the result was being delivered.
    public func noteWrite(_ rewrite: FileRewrite) {
        for index in bookmarks.indices {
            guard let current = knownObjects[bookmarks[index]]?.receive(rewrite, lexicalURL: documents[index]),
                  let published = current.fileObjectID,
                  SelectedFileIdentity(url: current.url)?.fileObjectID == published,
                  let data = boundBookmark(for: documents[index], requiring: published)
            else { continue }
            bookmarks[index] = data
            save()
            return
        }
    }

    public func resolve(_ url: URL) -> RecentFileDocumentResolution? {
        guard let index = documents.firstIndex(where: { PhysicalFileIdentity.matches($0, url) })
        else { return nil }
        var stale = false
        let record = unpack(bookmarks[index], fallbackLexicalURL: documents[index])
        guard let expected = record.fingerprint else {
            quarantineUnidentifiedBookmark(at: index)
            return nil
        }
        guard let resolved = try? URL(
            resolvingBookmarkData: record.bookmark,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else {
            if preservesUnavailableBookmarks {
                return nil
            }
            documents.remove(at: index)
            bookmarks.remove(at: index)
            save()
            return nil
        }
        let scope = FolderAccessScope(url: resolved)
        let standardized = resolved.standardizedFileURL
        // Bookmarks resolve path-first, so once an unrelated file sits at the
        // old path they resolve to *it*. Refuse it rather than open the wrong
        // file; the entry no longer refers to anything we can find.
        if Fingerprint(of: standardized) != expected {
            if preservesUnavailableBookmarks {
                return nil
            }
            documents.remove(at: index)
            bookmarks.remove(at: index)
            save()
            return nil
        }
        // The stored lexical path is only a display alias. Keep it while it
        // still identifies the bookmarked object; otherwise (the file moved and
        // an unrelated file may now sit at the old path) adopt the resolved
        // identity deliberately — `RecentFolderRoots.resolve`'s own rule (#183 F21).
        let lexical = documents[index].standardizedFileURL
        let lexicalStillIdentifiesIt = FileManager.default.fileExists(atPath: lexical.path)
            && PhysicalFileIdentity.matches(lexical, standardized)
        let reopened = lexicalStillIdentifiesIt ? lexical : standardized
        guard let selected = RecentFileDocumentResolution(
            lexicalURL: reopened, accessURL: standardized, expectedInode: expected.inode
        ) else { return nil }
        updateResolvedEntry(selected, at: index, record: record, stale: stale)
        _ = scope
        return selected
    }

    private func updateResolvedEntry(
        _ selected: RecentFileDocumentResolution, at index: Int, record: Unpacked, stale: Bool
    ) {
        let reopened = selected.lexicalURL
        defer {
            knownObjects[bookmarks[index]] = RecentWriteHistory(object: selected.fileObjectID, path: selected.accessURL)
        }
        let changedAlias = documents[index] != reopened
        if changedAlias {
            documents[index] = reopened
        }
        if stale, let refreshed = try? selected.accessURL.bookmarkData(options: .withSecurityScope) {
            bookmarks[index] = stored(bookmark: refreshed, lexicalURL: reopened, fingerprint: record.fingerprint)
            save()
        } else if changedAlias {
            bookmarks[index] = stored(bookmark: record.bookmark, lexicalURL: reopened, fingerprint: record.fingerprint)
            save()
        }
    }

    public func clear() {
        documents = []; bookmarks = []; unresolved = []
        knownObjects.removeAll()
        storeBookmarks([])
    }

    /// Root-relative file history for Quick Open ranking.
    public func relativePaths(under root: URL) -> Set<String> {
        let rootPath = root.standardizedFileURL.path
        var result: Set<String> = []
        for document in documents {
            let documentPath = document.standardizedFileURL.path
            guard documentPath.hasPrefix(rootPath + "/") else { continue }
            result.insert(String(documentPath.dropFirst(rootPath.count + 1)))
        }
        return result
    }

    /// Check for moves and missing targets at launch, after Open and before display.
    public func pruneMissingFiles() {
        var survivors: [(URL, Data)] = []
        var changed = false
        for (url, bookmark) in zip(documents, bookmarks) {
            if unpack(bookmark, fallbackLexicalURL: url).fingerprint == nil {
                unresolved.append(bookmark)
                changed = true
                continue
            }
            if FileManager.default.fileExists(atPath: url.path) {
                survivors.append((url, bookmark))
            } else if let moved = movedFile(for: bookmark) {
                // The lexical path vanished but the bookmark still finds the
                // file (it was moved/renamed): keep it under its new path.
                let record = unpack(bookmark, fallbackLexicalURL: nil)
                let updated = stored(bookmark: record.bookmark, lexicalURL: moved, fingerprint: record.fingerprint)
                knownObjects[updated] = knownObjects[bookmark]
                survivors.append((moved, updated))
                changed = true
            } else if preservesUnavailableBookmarks {
                // ENOENT can mean an unmounted volume or unavailable grant,
                // not just deliberate deletion. Retain uncertain identity;
                // explicit reauthorization or Clear owns its removal.
                survivors.append((url, bookmark))
            }
        }
        guard changed || survivors.count != documents.count else { return }
        documents = survivors.map(\.0)
        bookmarks = survivors.map(\.1)
        save()
    }

    private func reload() {
        var changed = false
        var seen: [URL] = []
        for data in storedBookmarks() {
            let record = unpack(data, fallbackLexicalURL: nil)
            // Old raw/wrapped bookmarks cannot establish that a path still
            // names the original file. Keep the record for explicit Open…
            // reauthorization, but never offer it as an actionable recent.
            guard record.fingerprint != nil else {
                unresolved.append(data)
                continue
            }
            var stale = false
            guard let url = try? URL(
                resolvingBookmarkData: record.bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) else {
                if preservesUnavailableBookmarks {
                    if let lexical = record.lexicalURL {
                        documents.append(lexical); bookmarks.append(data)
                    } else {
                        unresolved.append(data)
                    }
                } else {
                    changed = true
                }
                continue
            }
            let resolved = url.standardizedFileURL
            let lexical = record.lexicalURL ?? resolved
            guard !seen.contains(where: { PhysicalFileIdentity.matches($0, lexical) }), documents.count < 10 else {
                changed = true
                continue
            }
            seen.append(lexical)
            documents.append(lexical)
            let scope = FolderAccessScope(url: resolved)
            var loaded = data
            if stale, let refreshed = try? resolved.bookmarkData(options: .withSecurityScope) {
                loaded = stored(bookmark: refreshed, lexicalURL: lexical, fingerprint: record.fingerprint)
                changed = true
            }
            bookmarks.append(loaded)
            bindLoadedEntry(loaded, for: resolved, expected: record.fingerprint)
            _ = scope
        }
        if changed {
            save()
        }
        pruneMissingFiles()
    }

    public static func relocatedInstallationBookmarks(_ values: [Data],
                                                      map: (URL) throws -> URL?) throws -> [Data] {
        try values.map { data in
            // A legacy bookmark or a reused source path cannot prove the
            // mapped file came from the recorded object. Never mint an
            // identity for that path; preserve the original record instead.
            guard let stored = try? JSONDecoder().decode(StoredDocument.self, from: data),
                  let expected = stored.fingerprint,
                  Fingerprint(of: stored.lexicalURL) == expected,
                  let new = try map(stored.lexicalURL)
            else { return data }
            return try JSONEncoder().encode(StoredDocument(bookmark: new.bookmarkData(options: .withSecurityScope),
                                                           lexicalURL: new, fingerprint: Fingerprint(of: new)))
        }
    }

    private func save() {
        let live = Set(bookmarks)
        knownObjects = knownObjects.filter { live.contains($0.key) }
        storeBookmarks(bookmarks + unresolved)
    }
}

@MainActor private extension RecentFileDocuments {
    private func bindLoadedEntry(_ data: Data, for resolved: URL, expected: Fingerprint?) {
        guard let expected, let selected = SelectedFileIdentity(url: resolved),
              Fingerprint(of: resolved) == expected,
              SelectedFileIdentity(url: resolved) == selected else { return }
        knownObjects[data] = RecentWriteHistory(object: selected.fileObjectID, path: resolved)
    }

    func boundBookmark(for url: URL, requiring identity: PhysicalFileIdentity.FileObjectID) -> Data? {
        let physical = url.resolvingSymlinksInPath().standardizedFileURL
        guard let selected = SelectedFileIdentity(url: physical), selected.fileObjectID == identity,
              let fingerprint = Fingerprint(of: physical), fingerprint.inode == UInt64(identity.file),
              let bookmark = try? physical.bookmarkData(options: .withSecurityScope),
              SelectedFileIdentity(url: physical) == selected, SelectedFileIdentity(url: url) == selected
        else { return nil }
        let data = stored(bookmark: bookmark, lexicalURL: url, fingerprint: fingerprint)
        knownObjects[data] = RecentWriteHistory(object: identity, path: physical)
        return data
    }

    func quarantineUnidentifiedBookmark(at index: Int) {
        documents.remove(at: index)
        unresolved.append(bookmarks.remove(at: index))
        save()
    }

    /// Where a bookmark currently finds its file, if that file exists.
    func movedFile(for data: Data) -> URL? {
        var stale = false
        let record = unpack(data, fallbackLexicalURL: nil)
        guard let expected = record.fingerprint else { return nil }
        guard let url = try? URL(
            resolvingBookmarkData: record.bookmark,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return nil }
        let standardized = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardized.path),
              Fingerprint(of: standardized) == expected
        else { return nil }
        return standardized
    }

    func matchesExplicitlyOpenedFile(_ data: Data, _ opened: URL) -> Bool {
        let record = unpack(data, fallbackLexicalURL: nil)
        if record.lexicalURL?.standardizedFileURL == opened {
            return true
        }
        var stale = false
        guard let resolved = try? URL(
            resolvingBookmarkData: record.bookmark,
            options: [.withSecurityScope, .withoutUI],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return false }
        return PhysicalFileIdentity.matches(resolved, opened)
    }

    private func stored(bookmark: Data, lexicalURL: URL, fingerprint: Fingerprint?) -> Data {
        let record = StoredDocument(bookmark: bookmark, lexicalURL: lexicalURL, fingerprint: fingerprint)
        return (try? JSONEncoder().encode(record)) ?? bookmark
    }

    private func unpack(_ data: Data, fallbackLexicalURL: URL?) -> Unpacked {
        if let record = try? JSONDecoder().decode(StoredDocument.self, from: data) {
            return Unpacked(bookmark: record.bookmark, lexicalURL: record.lexicalURL, fingerprint: record.fingerprint)
        }
        return Unpacked(bookmark: data, lexicalURL: fallbackLexicalURL, fingerprint: nil)
    }

    func storedBookmarks() -> [Data] {
        preferences.recentFileBookmarks()
    }

    func storeBookmarks(_ bookmarks: [Data]) {
        preferences.storeRecentFileBookmarks(bookmarks)
    }
}

@MainActor private extension FileTreePreferences {
    func recentFileBookmarks() -> [Data] {
        store.recentFileBookmarks
    }

    func storeRecentFileBookmarks(_ bookmarks: [Data]) {
        store.recentFileBookmarks = bookmarks
    }
}

extension RecentFileDocuments {
    nonisolated static func admitsStructuredBookmark(_ data: Data) -> Bool {
        let record = try? JSONDecoder().decode(StoredDocument.self, from: data)
        return record?.lexicalURL.isFileURL == true
    }
}
