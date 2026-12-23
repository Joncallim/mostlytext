import FileCore
import Foundation

/// The recursive walk itself, isolated from the actor so it can run inside
/// `Task.detached` without capturing actor state, and so its symlink-loop
/// safety (new; `FileTree`'s own traversal is single-level/lazy and has no
/// equivalent guard — see `planning/epic-22-implementation.md` §2.1) is
/// independently testable.
///
/// Deliberately does not depend on `FileTree`'s `DirectoryReading`/
/// `FileSystemDirectoryReader`/`DirectoryEntry` (single-level-listing types
/// designed for the sidebar's lazy, expand-on-click model) — `TextSearch`
/// depends only on `FileCore` + Foundation (architecture doc §5.1), so this
/// is a small, deliberate, local duplication of "list one directory's
/// entries with the resource keys a recursive walk needs," not a shared
/// primitive.
struct DirectoryWalker: Sendable {
    private enum WalkFailure: Error {
        case directoryIdentityUnavailable
        case metadataUnavailable
        case pathBudgetExceeded
        case directoryBudgetExceeded
        case externalWatchBudgetExceeded
    }

    struct WalkResult: Sendable {
        let paths: [IndexedPath]
        let externalWatchPaths: [String]
    }

    private let listChildren: @Sendable (URL) throws -> [URL]
    private let readValues: @Sendable (URL) throws -> URLResourceValues

    private struct EntryKind {
        let directory: Bool
        let hidden: Bool
        let package: Bool
        let symbolicLink: Bool
    }

    private func kind(of url: URL) throws -> EntryKind {
        let values = try readValues(url)
        guard let directory = values.isDirectory,
              let hidden = values.isHidden,
              let package = values.isPackage,
              let symbolicLink = values.isSymbolicLink
        else { throw WalkFailure.metadataUnavailable }
        return EntryKind(directory: directory, hidden: hidden, package: package, symbolicLink: symbolicLink)
    }

    init() {
        listChildren = { directory in
            try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: Array(Self.resourceKeys),
                options: []
            )
        }
        readValues = { try $0.resourceValues(forKeys: Self.resourceKeys) }
    }

    /// Test seam for a directory that stops being enumerable during a walk.
    init(listChildren: @escaping @Sendable (URL) throws -> [URL]) {
        self.listChildren = listChildren
        readValues = { try $0.resourceValues(forKeys: Self.resourceKeys) }
    }

    /// Test seam for a child whose metadata becomes unavailable after listing.
    init(
        listChildren: @escaping @Sendable (URL) throws -> [URL],
        readValues: @escaping @Sendable (URL) throws -> URLResourceValues
    ) {
        self.listChildren = listChildren
        self.readValues = readValues
    }

    /// The inputs that stay constant across every recursive call, bundled
    /// so the recursive `walk` method takes one value instead of two
    /// separate parameters (SwiftLint's `function_parameter_count` limit).
    private struct WalkContext {
        let root: URL
        let physicalRoot: URL
        let excludedDirectoryNames: Set<String>
        let maximumPaths: Int
        let maximumDirectories: Int
        let maximumExternalWatchRoots: Int
    }

    /// Mutable walk bookkeeping: the ancestor chain (symlink-loop guard) and how many directories were entered.
    private struct WalkState {
        var visited: Set<IndexedDirectoryIdentity.Object> = []
        var directoriesEntered = 0
        var externalWatchRoots: Set<String> = []
    }

    /// A link such as `docs -> /` is followed on purpose (a linked directory is part of the project), so the
    /// walk needs an upper bound instead: past this many entries it stops rather than indexing a whole disk.
    static let defaultMaximumPaths = 250_000

    /// The loop guard only covers the ancestor chain, so a directory reached through N links is walked N times and
    /// a tree of links to empty directories grows multiplicatively without ever adding a path. Directory entries
    /// are budgeted too.
    static let defaultMaximumDirectories = 100_000
    static let defaultMaximumExternalWatchRoots = 256

    func walk(
        root: URL,
        excludedDirectoryNames: Set<String>,
        maximumPaths: Int = DirectoryWalker.defaultMaximumPaths,
        maximumDirectories: Int = DirectoryWalker.defaultMaximumDirectories
    ) throws -> [IndexedPath] {
        try walkWithWatchPaths(
            root: root,
            excludedDirectoryNames: excludedDirectoryNames,
            maximumPaths: maximumPaths,
            maximumDirectories: maximumDirectories
        ).paths
    }

    func walkWithWatchPaths(
        root: URL,
        excludedDirectoryNames: Set<String>,
        maximumPaths: Int = DirectoryWalker.defaultMaximumPaths,
        maximumDirectories: Int = DirectoryWalker.defaultMaximumDirectories,
        maximumExternalWatchRoots: Int = DirectoryWalker.defaultMaximumExternalWatchRoots
    ) throws -> WalkResult {
        var results: [IndexedPath] = []
        var state = WalkState()
        let context = WalkContext(
            root: root.standardizedFileURL,
            physicalRoot: root.resolvingSymlinksInPath().standardizedFileURL,
            excludedDirectoryNames: excludedDirectoryNames,
            maximumPaths: maximumPaths,
            maximumDirectories: maximumDirectories,
            maximumExternalWatchRoots: maximumExternalWatchRoots
        )
        try walk(
            directory: context.root,
            context: context,
            ancestorHidden: false,
            state: &state,
            into: &results
        )
        return WalkResult(paths: results, externalWatchPaths: state.externalWatchRoots.sorted())
    }

    private static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isHiddenKey,
        .isPackageKey,
        .isSymbolicLinkKey,
    ]

    private func walk(
        directory: URL,
        context: WalkContext,
        ancestorHidden: Bool,
        state: inout WalkState,
        into results: inout [IndexedPath]
    ) throws {
        guard !Task.isCancelled else { return }
        guard let identity = IndexedDirectoryIdentity(directory: directory) else {
            throw WalkFailure.directoryIdentityUnavailable
        }
        // Symlink loop guard over the ANCESTOR chain only. A walk-global "seen"
        // set would let whichever of `link -> v2` and `v2` is enumerated first
        // hide the other, so `v2/page.md` could vanish from the index depending
        // on directory enumeration order.
        guard state.visited.insert(identity.object).inserted else { return }
        defer { state.visited.remove(identity.object) }
        // An ancestor loop consumes no directory budget. A genuinely new
        // directory cannot be omitted from a ready index.
        guard state.directoriesEntered < context.maximumDirectories else {
            throw WalkFailure.directoryBudgetExceeded
        }
        state.directoriesEntered += 1
        // An unreadable child must not silently turn a partial scan into a
        // complete, actionable index. Let the owner publish `.failed`.
        let children = try listChildren(directory.resolvingSymlinksInPath())

        for child in children {
            guard !Task.isCancelled else { return }
            // A listed entry whose metadata cannot be read makes the scan
            // incomplete. Never publish the other paths as a ready index.
            let own = try kind(of: child)
            // Hidden entries are tagged, not dropped: an entry is hidden if
            // its own basename starts with `.` OR any ancestor directory
            // (below `root`) already is, so a non-dotfile inside a hidden
            // directory (e.g. `.github/workflows/ci.yml`) still counts as
            // hidden -- matching how every comparable tool treats hidden
            // directories, not just hidden filenames. Tagging (rather than
            // the previous unconditional skip) is what lets folder search
            // opt into hidden entries later without a second directory walk
            // (`IndexedPath.isHidden`'s own doc comment); Quick Open's
            // `query(_:)` filters them back out, so its own behavior is
            // unchanged.
            let isHidden = ancestorHidden || own.hidden
            let name = child.lastPathComponent
            // Resource values describe the link itself on some file
            // systems, so a symlink to a directory can report
            // `isDirectory == false` when queried unresolved — mirrors
            // `FileSystemDirectoryReader.contents(of:)`'s existing
            // resolve-and-recheck for symlinks (`DirectoryReading.swift`),
            // without which a symlinked directory would be misclassified as
            // a file and its subtree silently dropped from the index. A
            // failed target read must fail the whole snapshot for the same
            // reason as a failed primary metadata read.
            let target = own.symbolicLink ? try kind(of: child.resolvingSymlinksInPath()) : nil
            let isDirectory = own.directory || target?.directory == true
            let isPackage = own.package || target?.package == true
            // Rebind to the lexical parent so a symlinked root's children
            // keep the user-facing path, matching `FileTree`'s own
            // lexical-parent convention (`DirectoryReading.swift`).
            let lexicalChild = directory.appendingPathComponent(name, isDirectory: isDirectory)
            if isDirectory, isPackage {
                continue // `.app`, `.textbundle`, …: opaque directories, not files to open or search
            }
            if isDirectory {
                guard !context.excludedDirectoryNames.contains(name) else { continue }
                try recordExternalWatchTargetIfLinked(
                    child, isSymbolicLink: own.symbolicLink, context: context, state: &state
                )
                try walk(
                    directory: lexicalChild,
                    context: context,
                    ancestorHidden: isHidden,
                    state: &state,
                    into: &results
                )
            } else {
                // A capped snapshot is incomplete and cannot be published as
                // a ready index. The exact cap is valid until another file
                // would be added.
                guard results.count < context.maximumPaths else {
                    throw WalkFailure.pathBudgetExceeded
                }
                results.append(IndexedPath(
                    relativePath: relativePath(of: lexicalChild, relativeTo: context.root),
                    basename: name,
                    isHidden: isHidden,
                    indexedParent: identity
                ))
            }
        }
    }

    private func recordExternalWatchTargetIfLinked(
        _ link: URL,
        isSymbolicLink: Bool,
        context: WalkContext,
        state: inout WalkState
    ) throws {
        guard isSymbolicLink else { return }
        let targetPath = link.resolvingSymlinksInPath().standardizedFileURL.path
        let rootPath = context.physicalRoot.path
        guard targetPath != rootPath, !targetPath.hasPrefix(rootPath + "/") else { return }
        guard state.externalWatchRoots.contains(targetPath)
            || state.externalWatchRoots.count < context.maximumExternalWatchRoots
        else { throw WalkFailure.externalWatchBudgetExceeded }
        state.externalWatchRoots.insert(targetPath)
    }

    private func relativePath(of url: URL, relativeTo root: URL) -> String {
        let rootComponents = root.pathComponents
        let components = url.pathComponents
        guard components.count > rootComponents.count else { return url.lastPathComponent }
        return components[rootComponents.count...].joined(separator: "/")
    }
}
