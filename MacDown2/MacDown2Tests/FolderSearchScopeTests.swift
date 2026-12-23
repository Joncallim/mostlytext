import FileCore
import Foundation
@testable import MacDown2
import Testing
import TextSearch

extension FolderSearchModelTests {
    @Test func endToEndSearchFindsMatchesAcrossFiles() async throws {
        let tree = try TempTree(["a.txt": "hello world", "b.txt": "nothing here", "c.txt": "hello again"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = FolderSearchModel(index: index, debounce: .zero)

        model.setRoot(tree.root)
        model.query = "hello"
        await waitUntil { model.outcome != nil }

        #expect(Set(model.results.map(\.relativePath)) == ["a.txt", "c.txt"])
        #expect(model.outcome == .completed(filesSearched: 3, filesSkipped: 0, matchCount: 2))
        #expect(!model.isSearching)
    }

    @Test func oldRenderedRowCannotBorrowNewRootsSearchIdentity() async throws {
        let first = try TempTree(["same.md": "needle"])
        let second = try TempTree(["same.md": "needle"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: first.root)
        let model = FolderSearchModel(index: index, debounce: .zero)
        model.setRoot(first.root)
        model.query = "needle"
        await waitUntil { model.presentedResults.count == 1 }
        let oldRow = try #require(model.presentedResults.first)
        #expect(model.isCurrentResult(oldRow))

        model.setRoot(nil)
        #expect(!model.isCurrentResult(oldRow))
        await index.rebuild(root: second.root)
        model.setRoot(second.root)
        await waitUntil { model.presentedResults.count == 1 }
        let newRow = try #require(model.presentedResults.first)

        #expect(oldRow.match.relativePath == newRow.match.relativePath)
        #expect(oldRow.id != newRow.id)
        #expect(!model.isCurrentResult(oldRow))
        #expect(model.isCurrentResult(newRow))
    }

    @Test func emptyQueryClearsResultsWithoutSearching() async throws {
        let tree = try TempTree(["a.txt": "hello world"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = FolderSearchModel(index: index, debounce: .zero)
        model.setRoot(tree.root)

        model.query = "hello"
        await waitUntil { !model.results.isEmpty }

        model.query = ""

        #expect(model.results.isEmpty)
        #expect(model.outcome == nil)
        #expect(!model.isSearching)
    }

    @Test func filterChangesInvalidateReviewAndOpenTheSelectedOccurrence() async throws {
        let tree = try TempTree([
            "a.md": "ab ABa AB\r\n😀 AB", "b.txt": "AB", "drafts/note.md": "AB", ".hidden/page.md": "AB",
        ])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = FolderSearchModel(index: index, debounce: .zero)
        model.setRoot(tree.root)
        model.isReplaceVisible = true
        model.query = "AB"
        model.replacement = "X"
        await waitUntil { model.canReplace }
        #expect(model.results.count == 3)
        let previous = try #require(model.presentedResults.first { $0.match.relativePath == "a.md" })
        #expect(previous.match.matches.count == 4)
        model.requestReplace()
        let id = try #require(model.replaceConfirmation?.id)
        model.scope.options.isCaseSensitive = true
        #expect(model.matchRange(in: previous, at: 0) == nil)
        #expect(model.replaceConfirmation == nil)
        model.scope.options.isWholeWord = true
        model.scope.include = " *.md, *.markdown "
        model.scope.exclude = "drafts/**"
        await waitUntil { model.canReplace }
        #expect(model.results.map(\.relativePath) == ["a.md"])
        let selected = try #require(model.presentedResults.first)
        #expect(selected.match.matches.count == 2)
        #expect(model.matchRange(in: selected, at: 1) == NSRange(location: 14, length: 2))
        #expect(model.matchRange(in: selected, at: 2) == nil)
        #expect(model.matchRange(in: selected, at: -1) == nil)
        #expect(selected.match.locations.last?.line == 2)
        #expect(selected.match.locations.last?.column == 3)
        model.scope.includeHidden = true
        await waitUntil { model.canReplace }
        #expect(model.results.map(\.relativePath).sorted() == [".hidden/page.md", "a.md"])
        model.confirmReplace(id)
        #expect(model.replaceTask == nil)
        #expect(try String(contentsOf: tree.root.appendingPathComponent("a.md"), encoding: .utf8)
            == "ab ABa AB\r\n😀 AB")
        model.scope.include = ", ,"
        await waitUntil { model.outcome != nil }
        #expect(model.results.isEmpty)
        #expect(!model.canReplace)
    }

    @Test func regexErrorsAndTruncationBlockReplacement() async throws {
        let tree = try TempTree(["a.txt": String(repeating: "123 ", count: 1001)])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = FolderSearchModel(index: index, debounce: .zero)
        model.setRoot(tree.root)
        model.scope.options.isRegex = true
        model.query = "["
        await waitUntil { model.outcome != nil }
        guard case .invalidRegex = model.outcome else {
            Issue.record("invalid regex must be distinguishable from no matches")
            return
        }
        #expect(!model.canReplace)
        model.query = "[0-9]+"
        await waitUntil { model.outcome != nil }
        #expect(model.outcome == .truncated(filesSearched: 1, filesSkipped: 0, matchCount: 1000))
        #expect(!model.canReplace)
        model.requestReplace()
        #expect(model.replaceConfirmation == nil)
        model.scope.options.isRegex = false
        await waitUntil { model.outcome != nil }
        #expect(model.results.isEmpty)
    }
}

extension FolderSearchModelTests {
    @Test func clearingTheRootCancelsTheInFlightSearchTaskRatherThanJustDiscardingItsResult() async {
        let gate = PauseGate()
        let observedCancellation = ObservedBool()
        let model = FolderSearchModel(performSearch: { _, _, _ in
            await gate.waitUntilReleased()
            await observedCancellation.set(Task.isCancelled)
            return .completed(filesSearched: 0, filesSkipped: 0, matchCount: 0)
        })

        model.setRoot(URL(fileURLWithPath: "/tmp/old-root"))
        model.query = "needle"
        await gate.waitUntilPaused()

        // Clearing the root (rather than setting a different one) is
        // deliberate: `scheduleSearch` only re-runs against a non-`nil`
        // root, so this isolates "was the OLD task actually cancelled"
        // from "did a second search also get started", which a
        // root-to-root change would conflate.
        model.setRoot(nil)
        await gate.release()
        await observedCancellation.waitForSet()

        #expect(
            await observedCancellation.value,
            "changing the root must actually cancel the in-flight search task, not just discard its eventual result"
        )
        #expect(model.results.isEmpty)
        #expect(!model.isSearching)
    }
}

/// Blocks the model's own `performSearch` call at a known pause point
/// until the test explicitly releases it — mirrors
/// `WorkspaceSearchEngineTests`' own `PauseGate`, giving a real,
/// deterministic point to change the root from and check cancellation
/// against, rather than racing a hopeful "change it immediately" against
/// the search's own scheduling.
private actor PauseGate {
    private var isPaused = false
    private var releaseContinuation: CheckedContinuation<Void, Never>?
    private var pausedContinuations: [CheckedContinuation<Void, Never>] = []

    func waitUntilReleased() async {
        isPaused = true
        for continuation in pausedContinuations {
            continuation.resume()
        }
        pausedContinuations.removeAll()
        await withCheckedContinuation { releaseContinuation = $0 }
    }

    func waitUntilPaused() async {
        if isPaused {
            return
        }
        await withCheckedContinuation { pausedContinuations.append($0) }
    }

    func release() {
        releaseContinuation?.resume()
        releaseContinuation = nil
    }
}

/// A settable flag with a real wait point, used to deterministically
/// observe a value set from inside an async closure without polling.
private actor ObservedBool {
    private(set) var value = false
    private var continuation: CheckedContinuation<Void, Never>?

    func set(_ newValue: Bool) {
        value = newValue
        continuation?.resume()
        continuation = nil
    }

    func waitForSet(timeout _: Duration = .seconds(5)) async {
        guard !value else { return }
        await withCheckedContinuation { continuation = $0 }
    }
}
