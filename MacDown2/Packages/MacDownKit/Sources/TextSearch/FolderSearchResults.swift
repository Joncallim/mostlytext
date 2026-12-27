import FileCore
import Foundation

/// One file's worth of folder-search results. `revision` is the file's
/// state exactly as read for this search — the same value a later Replace
/// in Folder plan (Slice 7c) captures as its own per-file `expectedRevision`
/// baseline, so a file that changed between search and replace is detected
/// rather than silently overwritten (issue #112, invariant #6).
public struct FolderSearchMatch: Sendable, Equatable {
    public let relativePath: String
    public let matches: [SearchMatch]
    public let revision: FileRevision
    public let locations: [FolderSearchLocation]
    private let indexedParent: IndexedDirectoryIdentity?

    public init(
        relativePath: String, matches: [SearchMatch], revision: FileRevision, locations: [FolderSearchLocation] = [],
        indexedPath: IndexedPath? = nil
    ) {
        indexedParent = indexedPath?.relativePath == relativePath ? indexedPath?.indexedParent : nil
        self.locations = locations
        self.relativePath = relativePath
        self.matches = matches
        self.revision = revision
    }

    /// A hard-linked file can keep its ID when a directory link is
    /// retargeted. A click must still belong to the indexed directory.
    public func matchesIndexedParent(under root: URL) -> Bool {
        guard let indexedParent else { return false }
        let directory = root.appendingPathComponent(relativePath).deletingLastPathComponent()
        return IndexedDirectoryIdentity(directory: directory) == indexedParent
    }
}

/// How a `WorkspaceSearchEngine.search` call ended. `filesSkipped` counts
/// every file `FileStore.readSnapshot` could not turn into text — binary/
/// non-decodable content, a permission error, a symlink pointing at a
/// non-regular file (`FileStore`'s own pre-existing `.notRegularFile`
/// guard) — collapsed into one count rather than surfaced per-error-case,
/// since a folder search's own UI (Slice 7b) reports "N files could not be
/// searched," not a taxonomy of why.
public enum FolderSearchOutcome: Sendable, Equatable {
    case completed(filesSearched: Int, filesSkipped: Int, matchCount: Int)
    /// `maxMatches` was reached before every candidate file was visited —
    /// issue #112's own "bounded accumulation" with "explicit truncation,"
    /// never a silent cap. `filesSearched` only counts files actually
    /// searched before truncation, not the full candidate set.
    case truncated(filesSearched: Int, filesSkipped: Int, matchCount: Int)
    case cancelled
    /// A regex consumed its per-file or whole-search time budget. Streamed
    /// rows are incomplete and cannot authorize Replace in Folder.
    case timedOut(filesSearched: Int, filesSkipped: Int, matchCount: Int)
    /// The query failed to compile as a regex — a property of the QUERY,
    /// not any one file, detected once up front before any file is touched.
    case invalidRegex(String)
    /// The workspace index failed (its folder vanished or became unreadable),
    /// so "no results" would be a lie: nothing was searched (#183 F18).
    case indexUnavailable
}

/// Coordinates and a bounded, plain-text excerpt from the same snapshot as
/// the UTF-16 match. No substrings retain the rest of an indexed file.
public struct FolderSearchLocation: Equatable, Sendable {
    public let line: Int
    public let column: Int
    public let excerpt: String

    /// Matches arrive in increasing UTF-16 order. Traverse the source once,
    /// counting graphemes and treating CRLF as one logical line ending.
    static func collect(in text: String, for matches: [SearchMatch]) -> [Self]? {
        var output = [Self]()
        output.reserveCapacity(matches.count)
        var cursor = text.startIndex
        var lineStart = cursor
        var offset = 0
        var line = 1
        var column = 1
        var next = cursor
        var nextOffset = 0
        for match in matches {
            let target = match.range.location
            guard !Task.isCancelled else { return nil }
            while offset < target, cursor < text.endIndex {
                if next == cursor {
                    next = text.index(after: cursor)
                    nextOffset = offset + text.utf16.distance(from: cursor, to: next)
                }
                guard nextOffset <= target else { break }
                let unit = text.utf8[cursor]
                if unit == 10 || unit == 13 {
                    line += 1
                    column = 1
                    lineStart = next
                } else {
                    column += 1
                }
                cursor = next
                offset = nextOffset
                if (line + column).isMultiple(of: 4096), Task.isCancelled {
                    return nil
                }
            }
            // A regex can start inside a composed character. Match the
            // editor's count of characters in the prefix up to that offset.
            let position = column + (target > offset ? 1 : 0)
            output.append(Self(
                line: line, column: position,
                excerpt: excerpt(in: text, from: lineStart, at: cursor, interior: target - offset)
            ))
        }
        return output
    }

    private static func excerpt(
        in text: String, from start: String.Index, at cursor: String.Index, interior: Int
    ) -> String {
        // Do not leave a stray accent or half of an emoji at the leading
        // edge. Only look back within the fixed context budget.
        var before = text[start ..< cursor].utf16.suffix(16)
        while !before.isEmpty, before.startIndex.samePosition(in: text) == nil {
            before.removeFirst()
        }
        // A regex may target a scalar deep inside a single, very long
        // grapheme. Keep the matched scalar visible on a dotted circle.
        if interior > 76 {
            let hit = text.utf16.index(cursor, offsetBy: interior)
            return "◌" + suffix(in: text, at: hit)
        }
        return String(decoding: before, as: UTF16.self) + suffix(in: text, at: cursor)
    }

    private static func suffix(in text: String, at index: String.Index) -> String {
        var after = text.utf16[index...].prefix(80).prefix { $0 != 10 && $0 != 13 }
        if let last = after.last, UTF16.isLeadSurrogate(last) {
            after = after.dropLast()
        }
        // Prefer a full final grapheme. An unusually long first cluster
        // still needs a bounded scalar preview instead of an empty hit.
        var complete = after
        while !complete.isEmpty, complete.endIndex.samePosition(in: text) == nil {
            complete.removeLast()
        }
        return String(decoding: complete.isEmpty ? after : complete, as: UTF16.self)
    }
}
