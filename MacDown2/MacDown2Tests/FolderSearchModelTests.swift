import FileCore
import Foundation
@testable import MacDown2
import Testing
import TextSearch

/// EPIC-22 §6.16, Slice 7b — `FolderSearchModel`'s own pure query/results
/// logic, mirroring `QuickOpenModelTests`' own separation of model tests
/// from panel/view presentation and its `waitUntil`/gate-based approach to
/// testing actor-backed async work deterministically rather than via
/// timing.
@Suite("FolderSearchModel")
@MainActor
struct FolderSearchModelTests {
    @Test func denseResultsStreamInOrderWithoutInvalidatingTheListForEveryFile() async {
        let gate = SearchGate()
        let model = FolderSearchModel(performSearch: { _, query, onMatch in
            await gate.hold(query, onMatch: onMatch)
        }, publicationDelay: .seconds(60))
        model.setRoot(URL(fileURLWithPath: "/tmp/folder-search-burst"))
        model.query = "burst"
        await gate.waitUntilPending("burst")
        let matches = (0 ..< 520).map { index in
            FolderSearchMatch(
                relativePath: "row-\(index).txt",
                matches: [SearchMatch(range: NSRange(location: 0, length: 1))],
                revision: .placeholder
            )
        }
        var changes = [Int]()
        var previousCount = 0
        for match in matches {
            await gate.emit("burst", match: match)
            if previousCount != model.presentedResults.count {
                previousCount = model.presentedResults.count
                changes.append(previousCount)
            }
        }
        #expect(changes == [1, 257, 513])
        #expect(!model.canReplace)
        await gate.release("burst", with: .truncated(filesSearched: 520, filesSkipped: 0, matchCount: 520))
        await waitUntil { !model.isSearching }
        #expect(model.results == matches)
        #expect(model.presentedResults.map(\.match) == matches)
        #expect(model.presentedResults.map(\.slot) == Array(matches.indices))
        #expect(model.presentedResults.allSatisfy { model.isCurrentResult($0) })
        #expect(!model.canReplace)
    }

    @Test func sparseResultsAppearBeforeCompletionAndCannotFollowASwitch() async {
        let gate = SearchGate()
        let model = FolderSearchModel(performSearch: { _, query, onMatch in
            await gate.hold(query, onMatch: onMatch)
        })
        model.setRoot(URL(fileURLWithPath: "/tmp/folder-search-sparse"))
        model.query = "old"
        await gate.waitUntilPending("old")
        let matches = ["first", "second", "retired", "current"].map { name in
            FolderSearchMatch(
                relativePath: name, matches: [SearchMatch(range: NSRange(location: 0, length: 1))],
                revision: .placeholder
            )
        }
        await gate.emit("old", match: matches[0])
        #expect(model.results == [matches[0]])
        await gate.emit("old", match: matches[1])
        await waitUntil { model.results.count == 2 }
        #expect(model.isSearching)
        await gate.emit("old", match: matches[2])
        model.query = "new"
        await gate.waitUntilPending("new")
        await gate.emit("new", match: matches[3])
        await gate.release("old", with: .completed(filesSearched: 3, filesSkipped: 0, matchCount: 3))
        await gate.release("new", with: .completed(filesSearched: 1, filesSkipped: 0, matchCount: 1))
        await waitUntil { !model.isSearching }
        #expect(model.results == [matches[3]])
        #expect(model.presentedResults.map(\.match) == [matches[3]])
    }

    @Test func timedOutSearchKeepsStreamedRowsButCannotAuthorizeReplace() async {
        let streamed = FolderSearchMatch(
            relativePath: "a.txt", matches: [SearchMatch(range: NSRange(location: 0, length: 1))],
            revision: .placeholder
        )
        let model = FolderSearchModel(performSearch: { _, _, onMatch in
            await onMatch(streamed)
            return .timedOut(filesSearched: 1, filesSkipped: 1, matchCount: 1)
        })
        model.setRoot(URL(fileURLWithPath: "/tmp/folder-search-timeout"))
        model.query = "needle"
        await waitUntil { model.outcome != nil }

        #expect(model.results == [streamed])
        #expect(model.outcome == .timedOut(filesSearched: 1, filesSkipped: 1, matchCount: 1))
        #expect(model.unsearchedFileCount == 1)
        #expect(!model.canReplace)
        model.requestReplace()
        #expect(!model.isConfirmingReplace)
    }

    final class TempTree {
        let root: URL

        init(_ files: [String: String]) throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            for (relativePath, text) in files {
                let url = root.appendingPathComponent(relativePath)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try text.write(to: url, atomically: true, encoding: .utf8)
            }
        }

        deinit {
            try? FileManager.default.removeItem(at: root)
        }
    }

    @Test func rapidQueryEditsAreDebouncedIntoASingleRealSearch() async {
        // Coalesces rapid keystrokes into one real search, mirroring
        // `MarkdownParseSession.textDidChange`'s own acceptance test shape
        // -- but tests this end-to-end through `scheduleSearch`'s own
        // cancellation of a PENDING (still-debouncing) task, not just the
        // debounce mechanism in isolation.
        let callCount = CallCounter()
        let model = FolderSearchModel(performSearch: { _, _, _ in
            await callCount.increment()
            return .completed(filesSearched: 0, filesSkipped: 0, matchCount: 0)
        }, debounce: .milliseconds(20))
        model.setRoot(URL(fileURLWithPath: "/tmp/folder-search-debounce-test"))

        model.query = "a"
        model.query = "ab"
        model.query = "abc"

        // Settle on the search's own completion, not a fixed sleep: earlier
        // pending tasks are cancelled inside their debounce sleep and can
        // never reach `performSearch`, so once the last one finishes the
        // count is final.
        await waitUntil { model.outcome != nil }

        #expect(
            await callCount.value == 1,
            "rapid consecutive query edits must coalesce into a single real search, not one per keystroke"
        )
    }

    @Test func settingARootWithAnAlreadyTypedQueryRunsASearchAgainstIt() async throws {
        let tree = try TempTree(["a.txt": "needle"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = FolderSearchModel(index: index, debounce: .zero)

        // Query typed before any root is set: nothing to search against yet.
        model.query = "needle"
        #expect(!model.isSearching)
        #expect(model.results.isEmpty)

        model.setRoot(tree.root)
        await waitUntil { model.results.count == 1 }

        #expect(model.results.first?.relativePath == "a.txt")
    }

    @Test func aNewerQueryDiscardsALateArrivingStaleQuerysResult() async {
        // Forces the exact completion-order inversion `scheduleSearch`'s
        // generation counter exists to handle -- a NEWER query's outcome
        // committing before an OLDER, now-superseded query's own late
        // result streams in -- via a controllable `performSearch` seam,
        // the same shape as `QuickOpenModelTests.lateArrivingStaleQueryResultIsDiscarded`.
        let gate = SearchGate()
        let root = URL(fileURLWithPath: "/tmp/folder-search-model-tests")
        let staleMatch = FolderSearchMatch(
            relativePath: "stale.txt",
            matches: [SearchMatch(range: NSRange(location: 0, length: 1))],
            revision: .placeholder
        )
        let freshMatch = FolderSearchMatch(
            relativePath: "fresh.txt",
            matches: [SearchMatch(range: NSRange(location: 0, length: 1))],
            revision: .placeholder
        )
        let model = FolderSearchModel(performSearch: { _, query, onMatch in
            await gate.hold(query, onMatch: onMatch)
        })
        model.setRoot(root)

        model.query = "app" // generation 1 -- held, will stream staleMatch late
        model.query = "ban" // generation 2 -- held, will stream freshMatch first
        await gate.waitUntilPending("app")
        await gate.waitUntilPending("ban")

        // Resolve the NEWER query first -- exactly the inversion a real
        // single-actor search could never produce on its own.
        await gate.emit("ban", match: freshMatch)
        await gate.release("ban", with: .completed(filesSearched: 1, filesSkipped: 0, matchCount: 1))
        await waitUntil { model.results == [freshMatch] }

        // Now let the OLDER, already-superseded query stream and finish
        // LATE. A broken (or deleted) generation guard would let this
        // append onto the newer, already-committed results.
        await gate.emit("app", match: staleMatch)
        await gate.release("app", with: .completed(filesSearched: 1, filesSkipped: 0, matchCount: 1))
        await Task.yield()

        #expect(
            model.results == [freshMatch],
            "a late-arriving stale query's result must not be appended after a newer query committed"
        )
    }
}

private extension FileRevision {
    /// A stand-in revision for tests that only need a `FolderSearchMatch`
    /// to exist, not to be checked against a real on-disk file.
    static var placeholder: FileRevision {
        FileRevision(
            url: URL(fileURLWithPath: "/dev/null"),
            modificationDate: .distantPast,
            fileSize: 0,
            fileObjectID: nil,
            sha256: ""
        )
    }
}

/// A controllable stand-in for `WorkspaceSearchEngine.search`: each
/// distinct query string is held (via a real continuation, not a fixed
/// delay) until the test explicitly emits matches and releases it with a
/// chosen outcome, letting a test force any completion/streaming order it
/// wants — mirrors `QuickOpenModelTests`' own `QueryGate`, extended for a
/// streaming `onMatch` callback rather than a single return value.
private actor SearchGate {
    private var pending: [String: CheckedContinuation<FolderSearchOutcome, Never>] = [:]
    private var onMatchByQuery: [String: @Sendable (FolderSearchMatch) async -> Void] = [:]

    func hold(_ query: String,
              onMatch: @escaping @Sendable (FolderSearchMatch) async -> Void) async -> FolderSearchOutcome {
        onMatchByQuery[query] = onMatch
        return await withCheckedContinuation { pending[query] = $0 }
    }

    func emit(_ query: String, match: FolderSearchMatch) async {
        await onMatchByQuery[query]?(match)
    }

    func release(_ query: String, with outcome: FolderSearchOutcome) {
        pending.removeValue(forKey: query)?.resume(returning: outcome)
    }

    func waitUntilPending(_ query: String, timeout: Duration = .seconds(5)) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if pending[query] != nil {
                return
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
        Issue.record("Timed out waiting for query '\(query)' to become pending")
    }
}

/// Counts how many times a stub `performSearch` was actually invoked, for
/// asserting a debounce genuinely coalesced multiple scheduling attempts
/// into fewer real calls.
private actor CallCounter {
    private(set) var value = 0
    func increment() {
        value += 1
    }
}

/// A real wall-clock deadline, not a fixed iteration/yield-count budget —
/// same shape as `QuickOpenModelTests`' own `waitUntil` helper.
extension FolderSearchModelTests {
    func waitUntil(
        _ condition: @escaping @MainActor @Sendable () -> Bool,
        timeout: Duration = .seconds(5)
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if condition() {
                return
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
        Issue.record("Timed out waiting for FolderSearchModel to settle")
    }
}

extension FolderSearchModelTests {
    @Test func interruptedHiddenReviewCannotReselectBufferedOrNewPaths() async {
        let gate = SearchGate()
        let root = FileManager.default.temporaryDirectory
        let model = FolderSearchModel(performSearch: { _, _, onMatch in
            await gate.holdNext(onMatch: onMatch)
        }, publicationDelay: .seconds(60))
        model.setRoot(root)
        model.query = "needle"
        let files = ["a", "b", "c"].map { name in
            FolderSearchMatch(relativePath: name, matches: [SearchMatch(range: NSRange(location: 0, length: 6))],
                              revision: .placeholder)
        }
        let done = FolderSearchOutcome.completed(filesSearched: 2, filesSkipped: 0, matchCount: 2)
        await gate.waitUntilPending("1")
        for match in files.prefix(2) {
            await gate.emit("1", match: match)
        }
        await gate.release("1", with: done)
        await waitUntil { !model.isSearching }

        model.isReplaceVisible = true
        model.setIncluded(false, path: "b")
        model.isReplaceVisible = false
        model.indexDidRefresh(root: root)
        await gate.waitUntilPending("2")
        for match in files.prefix(2) {
            await gate.emit("2", match: match)
        }
        #expect(model.results.map(\.relativePath) == ["a"])
        model.indexDidRefresh(root: root)
        await gate.waitUntilPending("3")
        await gate.release("2", with: done)
        for match in files {
            await gate.emit("3", match: match)
        }
        await gate.release("3", with: .completed(filesSearched: 3, filesSkipped: 0, matchCount: 3))
        await waitUntil { !model.isSearching }
        #expect(model.includedResults.map(\.relativePath) == ["a"])
        #expect(model.excludedPaths == ["b", "c"])
    }

    @Test func canonicallyEqualDistinctFileNamesCannotShareARowOrAPermission() async {
        let model = FolderSearchModel(performSearch: { _, _, onMatch in
            for name in ["caf\u{e9}.md", "cafe\u{301}.md"] {
                await onMatch(FolderSearchMatch(
                    relativePath: name,
                    matches: [SearchMatch(range: NSRange(location: 0, length: 1))],
                    revision: .placeholder
                ))
            }
            return .completed(filesSearched: 2, filesSkipped: 0, matchCount: 2)
        })
        let root = FileManager.default.temporaryDirectory
        model.setRoot(root)
        model.query = "x"
        await waitUntil { !model.isSearching }
        #expect(model.outcome == .indexUnavailable)
        #expect(model.presentedResults.isEmpty)
        #expect(!model.canReplace)
        model.isReplaceVisible = true
        model.requestReplace()
        #expect(!model.isConfirmingReplace)
    }
}

private extension SearchGate {
    func holdNext(onMatch: @escaping @Sendable (FolderSearchMatch) async -> Void) async -> FolderSearchOutcome {
        await hold(String(onMatchByQuery.count + 1), onMatch: onMatch)
    }
}
