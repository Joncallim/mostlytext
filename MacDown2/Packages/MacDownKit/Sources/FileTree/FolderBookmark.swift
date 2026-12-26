import Foundation

/// Resolving an old bookmark can return the current occupant of its former
/// path. A stale result needs independent evidence before we reopen a tree
/// or refresh the grant. Older unprovable selections stay available for
/// explicit reauthorization.
public enum FolderBookmark {
    private static let keys: Set<URLResourceKey> = [
        .fileResourceIdentifierKey, .volumeIdentifierKey, .creationDateKey,
    ]

    public static func capture(_ url: URL) throws -> Data {
        try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: keys, relativeTo: nil)
    }

    public static func resolve(_ data: Data, stale: inout Bool) -> URL? {
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope, .withoutUI, .withoutMounting],
            relativeTo: nil, bookmarkDataIsStale: &stale
        ), url.isFileURL else { return nil }
        guard stale else { return url }
        // Read fresh values. The resolved URL can still carry cached
        // metadata from the original bookmark.
        let path = URL(fileURLWithPath: url.path, isDirectory: true)
        guard let before = URL.resourceValues(forKeys: keys, fromBookmarkData: data),
              let now = try? path.resourceValues(forKeys: keys),
              let birth = before.creationDate, birth == now.creationDate,
              before.volumeIdentifier?.isEqual(now.volumeIdentifier) == true,
              before.fileResourceIdentifier?.isEqual(now.fileResourceIdentifier) == true,
              FileTreeRootIdentity(url: path) != nil else { return nil }
        return url
    }
}
