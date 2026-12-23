import Foundation

public struct DirectoryDiff: Sendable, Equatable {
    public let added: [DirectoryEntry]
    public let removed: [DirectoryEntry]
    public let changed: [DirectoryEntry]
    public var isEmpty: Bool {
        added.isEmpty && removed.isEmpty && changed.isEmpty
    }
}

public enum FileTreeDiff {
    static func index(_ entries: [DirectoryEntry]) -> [String: DirectoryEntry]? {
        var paths: [String: DirectoryEntry] = [:]
        paths.reserveCapacity(entries.count)
        for entry in entries {
            guard paths.updateValue(entry, forKey: entry.url.path) == nil else { return nil }
        }
        return paths
    }

    public static func diff(old: [DirectoryEntry], new: [DirectoryEntry]) -> DirectoryDiff {
        // Directory URL hints intentionally differ from file URL hints. The
        // physical identity for a rescan is the standardized path, so a
        // directory→file transition is an attribute change, not a removal and
        // re-addition.
        // The model refuses ambiguous listings before publication. A caller
        // supplying them directly has no safe one-to-one correspondence.
        guard let oldByPath = index(old), let newByPath = index(new) else {
            return DirectoryDiff(added: new, removed: old, changed: [])
        }
        return DirectoryDiff(
            added: new.filter { oldByPath[$0.url.path] == nil },
            removed: old.filter { newByPath[$0.url.path] == nil },
            changed: new.filter { entry in oldByPath[entry.url.path].map { $0 != entry } ?? false }
        )
    }
}
