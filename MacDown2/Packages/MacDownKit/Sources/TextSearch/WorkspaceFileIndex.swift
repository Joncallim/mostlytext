import Foundation

/// Builds and holds an in-memory snapshot of every regular file under one
/// workspace root, for Quick Open's fuzzy lookup. Recursive traversal is
/// genuinely new in this codebase (`FileTree`'s own traversal is
/// single-level and lazy, expand-on-click only — see
/// `planning/epic-22-implementation.md` §2.1) and must not be confused with
/// or duplicate `FileTree`'s sidebar model.
///
/// An `actor` because building/rebuilding is a genuine, potentially
/// long-running background operation (target: off-main, visible progress/
/// ready state, per the epic's performance budgets) whose result must be
/// safely queryable while a rebuild is in flight.
public actor WorkspaceFileIndex {
    public enum State: Sendable, Equatable {
        case empty
        case building
        case ready(count: Int)
        case failed(String)
    }

    /// Status and paths captured in one actor turn; `.building` retains the
    /// prior complete paths until the next publication.
    public struct ReadSnapshot: Sendable {
        public let state: State
        public let paths: [IndexedPath]
        /// Changes on every path publication, including failure and clear.
        public let publishedGeneration: UInt64
    }

    public private(set) var state: State = .empty
    private var paths: [IndexedPath] = []
    private var publishedGeneration: UInt64 = 0
    /// Inverted index: ASCII byte value -> ascending indices into `paths`
    /// whose folded basename or relative path contains that byte anywhere.
    /// Built once whenever `paths` changes (index-build time), not on every
    /// `query(_:)` call — see `query`'s own doc comment for why a per-byte
    /// postings list, not just `FoldedText.asciiMask`'s own O(1)-per-candidate
    /// reject, was needed to meet the 100k-path budget (issue #112).
    private var postingsByASCIIByte: [UInt8: [Int]] = [:]
    private var generation = 0
    private var currentWalkTask: Task<DirectoryWalker.WalkResult, Error>?
    private let walk: @Sendable (URL, Set<String>) throws -> DirectoryWalker.WalkResult
    private var externalWatchPaths: [String] = []
    private let simulatedUnavailability: (@Sendable (URL) -> String?)?

    public init() {
        walk = { root, excludedDirectoryNames in
            try DirectoryWalker().walkWithWatchPaths(root: root, excludedDirectoryNames: excludedDirectoryNames)
        }
        simulatedUnavailability = nil
    }

    /// Test-only seam (package-internal, not part of the public API):
    /// substitutes the real `DirectoryWalker` with a caller-controlled
    /// closure, matching `DocumentFileMonitor`'s own established
    /// injectable-dependency shape for testing actor-based async work
    /// deterministically. Used to prove `rebuild` genuinely surfaces
    /// `.building` while a walk is in flight without depending on real
    /// disk-I/O timing being slow enough to observe -- a wall-clock race
    /// would be exactly the kind of non-deterministic test this project's
    /// own `RELEASE_HARDENING.md` §12 rules out.
    init(walk: @escaping @Sendable (URL, Set<String>) throws -> [IndexedPath]) {
        self.walk = { root, excluded in
            try DirectoryWalker.WalkResult(paths: walk(root, excluded), externalWatchPaths: [])
        }
        simulatedUnavailability = nil
    }

    /// Test-only failure seam. The real root check still runs first; tests
    /// can then force a failed walk without depending on permission bits,
    /// which sandboxed macOS runners may ignore.
    init(
        walk: @escaping @Sendable (URL, Set<String>) throws -> [IndexedPath],
        simulatedUnavailability: @escaping @Sendable (URL) -> String?
    ) {
        self.walk = { root, excluded in
            try DirectoryWalker.WalkResult(paths: walk(root, excluded), externalWatchPaths: [])
        }
        self.simulatedUnavailability = simulatedUnavailability
    }

    /// Rebuilds the index from `root`, discarding any previous snapshot
    /// only once the new one is ready (a query made while a rebuild is in
    /// flight still sees the last-good snapshot, never a half-built one —
    /// matching `FileTreeModel`'s own "stale generation" discipline).
    ///
    /// A rebuild that supersedes an in-flight one cancels it, so rapid
    /// repeated calls (e.g. fast workspace-root switching) don't pile up
    /// concurrent full directory walks; `DirectoryWalker.walk` checks
    /// `Task.isCancelled` between entries so a cancelled walk actually stops
    /// promptly rather than merely having its result discarded.
    public func rebuild(root: URL,
                        excluding excludedDirectoryNames: Set<String> = defaultExcludedDirectoryNames) async {
        guard !Task.isCancelled else { return }
        generation += 1
        let currentGeneration = generation
        state = .building
        currentWalkTask?.cancel()
        let walk = walk
        let task = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            return try walk(root, excludedDirectoryNames)
        }
        currentWalkTask = task
        // A root or window can retire without starting another walk.
        // Cancel this worker only. A successor may already own the index.
        let outcome = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }
        guard currentGeneration == generation else { return }
        // The walker can return partial results when cancelled.
        guard !Task.isCancelled else { clear(); return }
        guard case let .success(result) = outcome else {
            setPaths([])
            externalWatchPaths = []
            state = .failed(Self.unavailabilityReason(of: root) ?? String(
                localized: "The folder cannot be read.", bundle: .module
            ))
            return
        }
        // A vanished or unreadable root walks to an empty list, which would
        // read as a genuinely empty workspace and leave the previous
        // snapshot's rows usable. Report the failure and drop the stale
        // snapshot instead (#183 F18).
        if let failure = Self.unavailabilityReason(of: root) ?? simulatedUnavailability?(root) {
            setPaths([])
            externalWatchPaths = []
            state = .failed(failure)
            return
        }
        setPaths(result.paths)
        externalWatchPaths = result.externalWatchPaths
        state = .ready(count: result.paths.count)
    }

    /// A single actor turn binds the published index state to the physical
    /// symlink targets that the same walk entered.
    public func monitoringSnapshot() -> (state: State, externalWatchPaths: [String]) {
        (state, externalWatchPaths)
    }

    private static func unavailabilityReason(of root: URL) -> String? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return String(localized: "The folder is no longer available.", bundle: .module)
        }
        return FileManager.default.isReadableFile(atPath: root.path) ? nil : String(
            localized: "The folder cannot be read.",
            bundle: .module
        )
    }

    /// Discards the current snapshot and returns to `.empty` -- for when the
    /// workspace root closes (no folder open), so a stale snapshot from a
    /// previously-open folder can never leak into a later query against an
    /// empty workspace. Cancels any in-flight rebuild the same way a
    /// superseding `rebuild(root:)` would (EPIC-22 §6.15, Slice 6a).
    public func clear() {
        generation += 1
        currentWalkTask?.cancel()
        currentWalkTask = nil
        setPaths([])
        externalWatchPaths = []
        state = .empty
    }

    /// Every currently-indexed path, in the last rebuild's own walk order.
    /// Unlike `query(_:limit:)` (a fuzzy-ranked, capped subset for Quick
    /// Open), folder search (`WorkspaceSearchEngine`, Slice 7) needs every
    /// path the index knows about, since it is deciding which FILES to open
    /// and search, not ranking path strings against a typed query.
    ///
    /// `includeHidden` is folder search's own opt-in (issue #112's
    /// hidden-file toggle, `FolderSearchFilter.includeHidden`): `false` (the
    /// default) matches every existing caller's expectations exactly,
    /// including this method's own pre-existing behavior before hidden
    /// entries were tagged rather than dropped at walk time. Quick Open's
    /// `query(_:)` never calls this with `true` and has no way to.
    public func allPaths(includeHidden: Bool = false) -> [IndexedPath] {
        includeHidden ? paths : paths.filter { !$0.isHidden }
    }

    /// The folder-search input and its status from one actor turn. During
    /// `.building`, paths intentionally remain the prior complete snapshot;
    /// after `.failed`, both status and paths reflect the cleared index.
    public func allPathsSnapshot(includeHidden: Bool = false) -> ReadSnapshot {
        ReadSnapshot(
            state: state,
            paths: allPaths(includeHidden: includeHidden),
            publishedGeneration: publishedGeneration
        )
    }

    /// Rank a capped set of rows from the in-memory snapshot. Fold the
    /// query once and score only candidates from the postings intersection.
    /// Recent paths win ties within a tier. Cancellation discards partial
    /// rankings without changing the index or its publication generation.
    public func query(_ query: String, limit: Int = 100, recentRelativePaths: Set<String> = []) -> [IndexedPath] {
        guard limit > 0, !Task.isCancelled else { return [] }
        guard !query.isEmpty else { return visiblePrefix(limit: limit) }
        let foldedQuery = FuzzyPathScore.FoldedText(query)
        let candidates = candidateIndices(for: foldedQuery)
        typealias Match = (path: IndexedPath, score: Double)
        let ranksBefore: (Match, Match) -> Bool = {
            $0.score != $1.score ? $0.score > $1.score : $0.path.relativePath < $1.path.relativePath
        }
        // A common single letter can match most of the workspace. Retain
        // the top rows as each batch fills, then skip later matches that
        // cannot improve them. Stable sorting keeps earlier exact ties.
        let retainedCount = min(limit, candidates.count)
        let batchSize = retainedCount + min(retainedCount, candidates.count - retainedCount)
        var scored: [Match] = []
        scored.reserveCapacity(batchSize)
        var cutoff: Match?
        for position in candidates.indices {
            guard !Self.queryCancelled(at: position) else { return [] }
            let path = paths[candidates[position]]
            // Quick Open never surfaces hidden files (issue #112's
            // hidden-file toggle is a folder-search-only concern, per
            // `IndexedPath.isHidden`'s own doc comment) -- `paths` now
            // contains hidden entries too (tagged, not dropped, so folder
            // search can opt into them via `allPaths(includeHidden:)`), so
            // this filter is what keeps Quick Open's own behavior unchanged.
            guard !path.isHidden else { continue }
            let bonus = recentRelativePaths.contains(path.relativePath) ? Self.recentFileBonus : 0
            guard let score = FuzzyPathScore.score(
                foldedQuery: foldedQuery,
                foldedPath: path.foldedRelativePath,
                foldedBasename: path.foldedBasename,
                minimumUsefulScore: (cutoff?.score ?? 0) - bonus
            ) else {
                continue
            }
            let match = (path, score + bonus)
            if let cutoff, !ranksBefore(match, cutoff) {
                continue
            }
            scored.append(match)
            if batchSize > limit, scored.count == batchSize {
                scored.sort(by: ranksBefore)
                scored.removeLast(scored.count - limit)
                cutoff = scored.last
            }
        }
        guard !Task.isCancelled else { return [] }
        scored.sort(by: ranksBefore)
        return scored.prefix(limit).map(\.path)
    }

    /// Some workspaces have long runs of hidden files even for an empty query.
    private func visiblePrefix(limit: Int) -> [IndexedPath] {
        var visible: [IndexedPath] = []
        for position in paths.indices {
            guard !Self.queryCancelled(at: position) else { return [] }
            guard !paths[position].isHidden else { continue }
            visible.append(paths[position])
            if visible.count == limit {
                break
            }
        }
        return visible
    }

    /// Poll by scan position so sparse matches cannot skip checks.
    private static func queryCancelled(at position: Int) -> Bool {
        position.isMultiple(of: 256) && Task.isCancelled
    }

    /// Quick Open's ranked rows and status from one actor turn, including
    /// the same recent-file ranking as `query` without a second index read.
    public func querySnapshot(
        _ query: String,
        limit: Int = 100,
        recentRelativePaths: Set<String> = []
    ) -> ReadSnapshot {
        ReadSnapshot(
            state: state,
            paths: self.query(query, limit: limit, recentRelativePaths: recentRelativePaths),
            publishedGeneration: publishedGeneration
        )
    }

    /// Admit a visible row only against its exact ready path publication.
    public func isActionable(_ path: IndexedPath, publishedGeneration expected: UInt64) -> Bool {
        guard case .ready = state, publishedGeneration == expected else { return false }
        return paths.contains { $0 == path && !$0.isHidden }
    }

    /// Every gap between `FuzzyPathScore`'s own tiers (exact 1000, prefix
    /// 900, basename-fuzzy (500, 599], path-fuzzy (0, 99]) is at least 100,
    /// so adding this to any one candidate's score can never lift it into
    /// the next tier up — it only ever breaks a tie within the tier its
    /// underlying match quality already earned.
    private static let recentFileBonus: Double = 10

    /// Every match contains all distinct ASCII characters in the folded
    /// query. Intersect their postings smallest first to cut down scoring
    /// work. Using just the rarest list missed the 100k-path budget. With
    /// no ASCII characters, every path remains a candidate.
    private func candidateIndices(for foldedQuery: FuzzyPathScore.FoldedText) -> [Int] {
        var buckets: [[Int]] = []
        var seenBytes: Set<UInt8> = []
        for scalar in foldedQuery.scalars where scalar.isASCII {
            let byte = UInt8(scalar.value)
            guard seenBytes.insert(byte).inserted else { continue }
            buckets.append(postingsByASCIIByte[byte] ?? [])
        }
        guard !buckets.isEmpty else { return Array(paths.indices) }
        buckets.sort { $0.count < $1.count }
        var intersected = buckets[0]
        for bucket in buckets.dropFirst() where !intersected.isEmpty {
            guard !Task.isCancelled else { return [] }
            intersected = Self.intersectSortedAscending(intersected, bucket)
        }
        return intersected
    }

    /// Merge-based intersection of two ascending, duplicate-free index
    /// arrays — both always are, since `setPaths` appends each path's index
    /// to a given byte's postings list at most once, in ascending
    /// enumeration order.
    private static func intersectSortedAscending(_ first: [Int], _ second: [Int]) -> [Int] {
        var result: [Int] = []
        result.reserveCapacity(min(first.count, second.count))
        var firstIndex = first.startIndex
        var secondIndex = second.startIndex
        while firstIndex < first.count, secondIndex < second.count {
            if first[firstIndex] == second[secondIndex] {
                result.append(first[firstIndex])
                firstIndex += 1
                secondIndex += 1
            } else if first[firstIndex] < second[secondIndex] {
                firstIndex += 1
            } else {
                secondIndex += 1
            }
        }
        return result
    }

    /// Replaces `paths` and rebuilds `postingsByASCIIByte` to match —
    /// callers are responsible for setting `state` themselves afterward,
    /// since `.ready(count:)` (a real rebuild/seed) and `.empty` (`clear()`)
    /// mean different things this helper has no way to infer from `paths`
    /// alone (an empty root is `.empty`, not `.ready(count: 0)`).
    private func setPaths(_ newPaths: [IndexedPath]) {
        publishedGeneration &+= 1
        paths = newPaths
        var postings: [UInt8: [Int]] = [:]
        for (index, path) in newPaths.enumerated() {
            var seenBytes: Set<UInt8> = []
            for scalar in path.foldedBasename.scalars where scalar.isASCII {
                let byte = UInt8(scalar.value)
                if seenBytes.insert(byte).inserted {
                    postings[byte, default: []].append(index)
                }
            }
            for scalar in path.foldedRelativePath.scalars where scalar.isASCII {
                let byte = UInt8(scalar.value)
                if seenBytes.insert(byte).inserted {
                    postings[byte, default: []].append(index)
                }
            }
        }
        postingsByASCIIByte = postings
    }

    /// Seed a ready in-memory snapshot for query tests and the 100k-path
    /// benchmark without including directory traversal in the timing.
    func seedForTesting(_ paths: [IndexedPath]) {
        generation += 1
        currentWalkTask?.cancel()
        currentWalkTask = nil
        setPaths(paths)
        externalWatchPaths = []
        state = .ready(count: paths.count)
    }

    /// Directory names never worth indexing — build output, VCS metadata,
    /// dependency caches. Mirrors the kind of exclusion any workspace
    /// indexer needs; not a `FileTree` sidebar concern (the sidebar shows
    /// these if the user expands into them; Quick Open should not surface
    /// thousands of build artefacts by default).
    public static let defaultExcludedDirectoryNames: Set<String> = [
        ".git", ".build", ".swiftpm", "node_modules", "DerivedData", ".DS_Store",
    ]
}
