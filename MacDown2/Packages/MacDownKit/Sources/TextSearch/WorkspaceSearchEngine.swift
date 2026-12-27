import FileCore
import Foundation

/// Search a single workspace snapshot on a cancellable actor. Directory
/// exclusions and hidden-file tagging belong to the index. FileCore
/// rechecks the selected folder and the actual opened file before any
/// excerpt or replacement range can leave this actor.
public actor WorkspaceSearchEngine {
    /// A generous default — large enough that an ordinary project's search
    /// never hits it, small enough that a genuinely pathological query (a
    /// single common character across a huge tree) cannot grow the result
    /// set without bound before the caller even sees the first result.
    public static let defaultMaxMatches = 5000
    static let maximumPerFile = 1000
    static let regexSearchBudget: Duration = .seconds(10)

    /// Test-only injectable seams (package-internal, not part of the public
    /// API), bundled into one struct so `init(seams:)` can stay a single,
    /// always-non-optional-parameter overload distinct from `public init()`
    /// — three individually-defaulted closures would make `init()` itself
    /// ambiguous between the public and test-only initializers.
    struct TestSeams: Sendable {
        /// Shortens the whole-search budget for a deterministic expiry test.
        /// Production always uses the default ten-second value.
        var regexSearchBudget: Duration = WorkspaceSearchEngine.regexSearchBudget
        /// Pauses after the one index snapshot has been captured, so a test
        /// can change the index before the search consumes that snapshot.
        var afterIndexSnapshot: (@Sendable () async -> Void)?
        /// Called once per file, immediately before that file's own
        /// cancellation check — mirrors `WorkspaceFileIndex`'s own
        /// established `init(walk:)` injectable-dependency precedent for
        /// testing actor-based async work deterministically. A real
        /// caller's own `Task.cancel()` races `search`'s own loop with no
        /// guaranteed ordering (confirmed empirically: a naive "cancel
        /// immediately after creating the task" test was found to let 2 of
        /// 200 files through before the cancellation flag was observed), so
        /// a genuine test of "cancelling produces no result" needs a real
        /// pause point to cancel from, not a hopeful race.
        var beforeEachFile: (@Sendable () async -> Void)?
        /// Called once per file that was actually read, immediately after
        /// that file's own matches have been computed but before they are
        /// published — the pause point a test needs to prove that
        /// cancellation discovered AFTER a (possibly slow) per-file match is
        /// still honored: without this seam, a naive test can only cancel
        /// BEFORE a file starts, never mid-file, so it could never have
        /// caught the gap this seam's own test
        /// (`cancellingAfterAFilesMatchesAreComputedDiscardsThatFilesResult`)
        /// exists to close.
        var afterMatchingFile: (@Sendable () async -> Void)?
        /// Substitutes the real `FileStore.readSnapshot` call for one
        /// specific path (returning the real read for every other path) —
        /// lets a permission-failure test be deterministic rather than
        /// depending on `chmod`'s own platform/sandbox-dependent timing
        /// (a sandboxed test runner, or running as root, can silently
        /// ignore permission bits entirely).
        var readSnapshot: (@Sendable (URL, IndexedPath) -> FileSnapshot?)?
    }

    private let seams: TestSeams

    public init() {
        seams = TestSeams()
    }

    init(seams: TestSeams) {
        self.seams = seams
    }

    /// Streams one `FolderSearchMatch` per file with at least one match, in
    /// `index`'s own indexed order, `await`-ing `onMatch` for each before
    /// moving on to the next file — never buffering the whole result set
    /// internally, so a caller can render results as they arrive rather
    /// than waiting for the whole tree to finish. `onMatch` is itself
    /// `async` (not fire-and-forget) so a caller that needs to hop across
    /// an actor boundary to record a result (a `@MainActor` view model,
    /// say) can do so deterministically, with `search` itself not moving on
    /// to the next file until that hop completes — no unstructured `Task`
    /// the engine has no way to wait for.
    ///
    /// Cancellation is checked at three points per file, not just one:
    /// before it is read (between files), immediately after its matches are
    /// computed (a slow regex against a large file is exactly where a
    /// superseded search must still stop promptly, even though
    /// `TextSearchEngine` checks cancellation and expiry at ICU progress
    /// callbacks), and immediately after
    /// the awaited `onMatch` callback returns — so a cancellation observed
    /// during any of those three windows always yields `.cancelled` with no
    /// further file's result published, never a late `.completed`/
    /// `.truncated` outcome carrying one extra, stale result computed after
    /// the caller had already moved on (a changed workspace root, a
    /// superseded query generation).
    ///
    /// Bounded accumulation (issue #112) is enforced at the matching layer
    /// itself, not just by truncating an already-fully-computed result
    /// afterward: each file is matched with `TextSearchEngine`'s own
    /// `matchLimit` set to this file's remaining share of `maxMatches`, so
    /// a single pathological file (millions of matches) can never force an
    /// unbounded `[SearchMatch]` allocation before its result is capped.
    public func search(
        root: URL,
        index: WorkspaceFileIndex,
        rootAuthority: FileStoreRootAuthority? = nil,
        query: String,
        options: SearchOptions,
        filter: FolderSearchFilter = FolderSearchFilter(),
        maxMatches: Int = WorkspaceSearchEngine.defaultMaxMatches,
        onMatch: @escaping @Sendable (FolderSearchMatch) async -> Void
    ) async -> FolderSearchOutcome {
        guard !query.isEmpty else { return .completed(filesSearched: 0, filesSkipped: 0, matchCount: 0) }
        let regexDeadline = ContinuousClock.now.advanced(by: seams.regexSearchBudget)

        // Validate the regex exactly once, against an empty buffer, before
        // touching any file: a compile failure is a property of the
        // pattern alone (`NSRegularExpression` compilation never depends on
        // the text it is later run against), so this both fails fast and
        // avoids silently recompiling the same pattern once per candidate
        // file below.
        if let failure = Self.validationFailure(query: query, options: options, deadline: regexDeadline) {
            return failure
        }

        let authority = rootAuthority ?? (try? FileStoreRootAuthority(root: root))
        guard authority != nil || seams.readSnapshot != nil else { return .indexUnavailable }
        let snapshot = await index.allPathsSnapshot(includeHidden: filter.includeHidden)
        await seams.afterIndexSnapshot?()
        if case .failed = snapshot.state {
            return .indexUnavailable
        }
        let context = SearchContext(
            root: root, authority: authority, query: query, options: options, filter: filter.matcher,
            regexDeadline: regexDeadline, onMatch: onMatch
        )
        return await scan(snapshot.paths, context: context, maxMatches: maxMatches)
    }

    private func scan(
        _ paths: [IndexedPath], context: SearchContext, maxMatches: Int
    ) async -> FolderSearchOutcome {
        var filesSearched = 0
        var filesSkipped = 0
        var totalMatches = 0
        var fileTruncated = false

        for path in paths {
            await seams.beforeEachFile?()
            if Task.isCancelled {
                return .cancelled
            }
            if context.options.isRegex, ContinuousClock.now >= context.regexDeadline {
                return .timedOut(filesSearched: filesSearched, filesSkipped: filesSkipped,
                                 matchCount: totalMatches)
            }

            let remaining = maxMatches - totalMatches
            guard remaining > 0 else {
                return .truncated(filesSearched: filesSearched, filesSkipped: filesSkipped, matchCount: totalMatches)
            }

            let stepOutcome = await processFile(
                path, context: context, remaining: min(remaining, Self.maximumPerFile)
            )
            if case .published(_, true) = stepOutcome {
                fileTruncated = true
            }
            switch apply(
                stepOutcome,
                filesSearched: &filesSearched,
                filesSkipped: &filesSkipped,
                totalMatches: &totalMatches
            ) {
            case .keepGoing:
                continue
            case let .stop(outcome):
                return outcome
            }
        }

        if fileTruncated {
            return .truncated(filesSearched: filesSearched, filesSkipped: filesSkipped, matchCount: totalMatches)
        }
        return .completed(filesSearched: filesSearched, filesSkipped: filesSkipped, matchCount: totalMatches)
    }

    /// The per-file inputs that stay constant across one whole `search`
    /// call, bundled so `processFile` takes one value instead of four
    /// separate parameters (SwiftLint's `function_parameter_count` limit).
    private struct SearchContext {
        let root: URL
        let authority: FileStoreRootAuthority?
        let query: String
        let options: SearchOptions
        let filter: FolderSearchFilter.Matcher
        let regexDeadline: ContinuousClock.Instant
        let onMatch: @Sendable (FolderSearchMatch) async -> Void
    }

    private enum FileStepOutcome {
        case skippedByFilter
        case skippedUnreadable
        case cancelled
        case timedOut
        case invalidRegex(String)
        case noMatches
        case published(matchCount: Int, wasCapped: Bool)
        case publishedThenTimedOut(matchCount: Int)
    }

    private enum LoopSignal {
        case keepGoing
        case stop(FolderSearchOutcome)
    }

    /// Turns one file's `FileStepOutcome` into the loop's own counter
    /// updates and next action, so `search`'s own body stays a plain
    /// dispatch instead of absorbing this switch's own branching into its
    /// cyclomatic complexity (SwiftLint's `cyclomatic_complexity` limit).
    private func apply(
        _ stepOutcome: FileStepOutcome,
        filesSearched: inout Int,
        filesSkipped: inout Int,
        totalMatches: inout Int
    ) -> LoopSignal {
        switch stepOutcome {
        case .skippedByFilter:
            return .keepGoing
        case .skippedUnreadable:
            filesSkipped += 1
            return .keepGoing
        case .cancelled:
            return .stop(.cancelled)
        case .timedOut:
            return .stop(.timedOut(filesSearched: filesSearched, filesSkipped: filesSkipped,
                                   matchCount: totalMatches))
        case let .invalidRegex(message):
            return .stop(.invalidRegex(message))
        case .noMatches:
            filesSearched += 1
            return .keepGoing
        case let .published(matchCount, _):
            filesSearched += 1
            totalMatches += matchCount
            return .keepGoing
        case let .publishedThenTimedOut(matchCount):
            filesSearched += 1
            totalMatches += matchCount
            return .stop(.timedOut(filesSearched: filesSearched, filesSkipped: filesSkipped,
                                   matchCount: totalMatches))
        }
    }

    /// Searches one file. `remaining` bounds matching to the unpublished
    /// share of `maxMatches`, with one extra match to detect truncation.
    private func processFile(
        _ path: IndexedPath,
        context: SearchContext,
        remaining: Int
    ) async -> FileStepOutcome {
        guard context.filter.matches(path) else {
            return Self.interruption(for: context) ?? .skippedByFilter
        }
        let snapshot = readSnapshot(context: context, path: path)
        if let interruption = Self.interruption(for: context) {
            return interruption
        }
        guard let snapshot else { return .skippedUnreadable }

        // One extra match distinguishes exact capacity from truncation.
        let found: [SearchMatch]
        do {
            let perFileDeadline = ContinuousClock.now.advanced(by: TextSearchEngine.regexMatchBudget)
            found = try TextSearchEngine.matches(
                in: snapshot.text, query: context.query, options: context.options,
                matchLimit: remaining + 1, regexDeadline: min(perFileDeadline, context.regexDeadline)
            )
        } catch {
            if Task.isCancelled {
                return .cancelled
            }
            switch error {
            case .cancelled:
                return .cancelled
            case .timedOut:
                return .timedOut
            case let .invalidRegex(message): return .invalidRegex(message)
            }
        }
        await seams.afterMatchingFile?()
        if let interruption = Self.interruption(for: context) {
            return interruption
        }
        guard !found.isEmpty else { return .noMatches }

        return await publish(found, snapshot: snapshot, path: path, remaining: remaining,
                             context: context)
    }

    private func publish(
        _ found: [SearchMatch], snapshot: FileSnapshot, path: IndexedPath, remaining: Int, context: SearchContext
    ) async -> FileStepOutcome {
        let capped = found.count > remaining ? Array(found.prefix(remaining)) : found
        guard let locations = FolderSearchLocation.collect(in: snapshot.text, for: capped) else { return .cancelled }
        if let interruption = Self.interruption(for: context) {
            return interruption
        }
        await context.onMatch(FolderSearchMatch(
            relativePath: path.relativePath, matches: capped, revision: snapshot.revision,
            locations: locations, indexedPath: path
        ))
        return Self.publicationOutcome(
            context: context, matchCount: capped.count, wasCapped: capped.count < found.count
        )
    }

    private static func interruption(for context: SearchContext) -> FileStepOutcome? {
        if Task.isCancelled {
            return .cancelled
        }
        if context.options.isRegex, ContinuousClock.now >= context.regexDeadline {
            return .timedOut
        }
        return nil
    }

    private static func publicationOutcome(context: SearchContext, matchCount: Int,
                                           wasCapped: Bool) -> FileStepOutcome {
        if let interruption = interruption(for: context) {
            if case .cancelled = interruption {
                return .cancelled
            }
            return .publishedThenTimedOut(matchCount: matchCount)
        }
        return .published(matchCount: matchCount, wasCapped: wasCapped)
    }

    /// Enforced on the opened descriptor before allocating the read buffer.
    static let maximumSearchableFileSize = 32 * 1024 * 1024

    private func readSnapshot(context: SearchContext, path: IndexedPath) -> FileSnapshot? {
        if let override = seams.readSnapshot {
            return override(context.root, path)
        }
        guard let authority = context.authority else { return nil }
        let url = context.root.appendingPathComponent(path.relativePath)
        return try? FileStore().readSnapshot(
            from: url, under: authority, indexedParent: path.indexedParent, maximumBytes: Self.maximumSearchableFileSize
        )
    }

    private static func validationFailure(query: String, options: SearchOptions,
                                          deadline: ContinuousClock.Instant) -> FolderSearchOutcome? {
        do {
            _ = try TextSearchEngine.matches(
                in: "", query: query, options: options, matchLimit: nil,
                regexDeadline: min(ContinuousClock.now.advanced(by: TextSearchEngine.regexMatchBudget), deadline)
            )
            return nil
        } catch {
            // `matches` throws only SearchQueryError; preserve its distinct
            // invalid, cancellation, and expiry outcomes during admission.
            switch error {
            case let .invalidRegex(message):
                return .invalidRegex(message)
            case .cancelled:
                return .cancelled
            case .timedOut:
                return .timedOut(filesSearched: 0, filesSkipped: 0, matchCount: 0)
            }
        }
    }
}
