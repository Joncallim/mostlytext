import Foundation
@testable import MacDown2
import Testing
import TextSearch

/// Model tests use real temporary trees for index behavior and held
/// reads for cancellation and out-of-order completions.
@Suite("QuickOpenModel")
@MainActor
struct QuickOpenModelTests {
    private final class TempTree {
        let root: URL

        init(_ files: [String]) throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            for relativePath in files {
                let url = root.appendingPathComponent(relativePath)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try Data().write(to: url)
            }
        }

        deinit {
            try? FileManager.default.removeItem(at: root)
        }
    }

    @Test func refreshWithNoQueryShowsIndexedFiles() async throws {
        let tree = try TempTree(["a.md", "b.swift"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = QuickOpenModel(index: index)

        model.refresh()
        await waitUntil { model.results.count == 2 }

        #expect(Set(model.results.map(\.relativePath)) == ["a.md", "b.swift"])
    }

    @Test func queryFuzzyFiltersTheIndexedFiles() async throws {
        let tree = try TempTree(["WindowCoordinator.swift", "unrelated.txt"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = QuickOpenModel(index: index)

        model.query = "wico"
        await waitUntil { model.results.count == 1 }

        #expect(model.results.first?.relativePath == "WindowCoordinator.swift")
    }

    @Test func unchangedFieldWriteKeepsTheSelectedResultActionable() async throws {
        let tree = try TempTree(["a.md"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = QuickOpenModel(index: index)
        model.query = "a.md"
        await waitUntil { model.selectedResult != nil }
        let selected = try #require(model.selectedResult)

        model.query = "a.md" // SwiftUI can write this unchanged value on Return.
        #expect(model.selectedResult == selected)
        #expect(!model.isSearching)
    }

    @Test func rapidTypingEndsOnTheLastTypedQuerysResults() async throws {
        let tree = try TempTree(["apple.txt", "banana.txt"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = QuickOpenModel(index: index)

        model.query = "app"
        model.query = "ban"
        await waitUntil { model.results.count == 1 }

        #expect(model.results.first?.relativePath == "banana.txt")
    }

    @Test func supersededQueuedReadNeverReachesTheIndex() async throws {
        let model = QuickOpenModel { query in
            #expect(query == "new")
            return .init(paths: [], isUnavailable: false)
        }
        model.query = "old"
        let queued = try #require(model.pendingQueryForTesting)
        model.query = "new"
        await queued.value
        await model.pendingQueryForTesting?.value
        #expect(!model.isSearching)
    }

    @Test func lateArrivingStaleQueryResultIsDiscarded() async throws {
        let gate = QueryGate()
        let staleResult = [IndexedPath(relativePath: "stale.txt", basename: "stale.txt")]
        let freshResult = [IndexedPath(relativePath: "fresh.txt", basename: "fresh.txt")]
        let model = QuickOpenModel(performRead: { query in await gate.hold(query) })

        // Wait until the older read is in flight. A superseded read that
        // has not started should be skipped entirely.
        model.query = "app"
        await gate.waitUntilPending("app")
        let stale = try #require(model.pendingQueryForTesting)
        model.query = "ban"
        #expect(stale.isCancelled)
        await gate.waitUntilPending("ban")

        await gate.release("ban", with: freshResult)
        await waitUntil { model.results == freshResult }

        // Cancellation alone does not prevent an uncooperative late reply.
        await gate.release("app", with: staleResult)
        await stale.value

        #expect(model.results == freshResult, "a late-arriving stale query result must not overwrite the newer one")
    }

    @Test func outstandingReadDoesNotKeepTheModelAlive() async throws {
        let gate = QueryGate()
        var model: QuickOpenModel? = QuickOpenModel(performRead: { query in await gate.hold(query) })
        let released = { [weak model] in model == nil }
        model?.query = "held"
        await gate.waitUntilPending("held")
        let held = try #require(model?.pendingQueryForTesting)
        model = nil
        #expect(released())
        #expect(held.isCancelled)
        await gate.release("held", with: [])
        await held.value
    }

    @Test func closingStopsSearchAndRejectsLateRefreshAfterReopening() async throws {
        let gate = QueryGate()
        let model = QuickOpenModel(performRead: { query in await gate.hold(query) })
        let submission = QuickOpenSubmission(model: model, onOpen: { _ in false }, onDismiss: {})
        model.query = "old"
        await gate.waitUntilPending("old")
        let pending = try #require(model.pendingQueryForTesting)
        submission.panelWillClose()
        #expect(pending.isCancelled)
        #expect(!model.isSearching)

        let fresh = [IndexedPath(relativePath: "new.md", basename: "new.md")]
        let reopened = QuickOpenModel(performRead: { _ in .init(paths: fresh, isUnavailable: false) })
        reopened.refresh()
        await reopened.pendingQueryForTesting?.value
        model.refresh() // A failed submission can request a refresh after dismissal.
        #expect(model.pendingQueryForTesting == nil)
        await gate.release("old", with: fresh)
        await pending.value
        #expect(model.selectedResult == nil)
        #expect(reopened.selectedResult?.path == fresh.first)
    }

    @Test func rowsFromThePreviousQueryAreNotActionableWhileANewQueryIsPending() async {
        let gate = QueryGate()
        let oldRows = [IndexedPath(relativePath: "old.txt", basename: "old.txt")]
        let newRows = [IndexedPath(relativePath: "new.txt", basename: "new.txt")]
        let model = QuickOpenModel(performRead: { query in await gate.hold(query) })

        model.query = "old"
        await gate.waitUntilPending("old")
        await gate.release("old", with: oldRows)
        await waitUntil { model.results == oldRows }
        #expect(model.selectedResult?.path == oldRows.first)

        model.query = "new" // the old rows are still displayed, but belong to the previous query
        await gate.waitUntilPending("new")
        #expect(model.results == oldRows)
        #expect(model.selectedResult == nil, "Return/click must not open a row from the superseded query")

        await gate.release("new", with: newRows)
        await waitUntil { model.results == newRows }
        #expect(model.selectedResult?.path == newRows.first)
    }

    @Test func anUnavailableIndexIsReportedDistinctlyFromNoMatches() async {
        let unavailable = UnavailableFlag()
        let model = QuickOpenModel(performRead: { _ in
            let isUnavailable = await unavailable.value
            return .init(paths: [], isUnavailable: isUnavailable)
        })

        model.refresh()
        await waitUntil { !model.isSearching }
        #expect(!model.isIndexUnavailable, "an empty result from a healthy index is just 'no matches'")

        await unavailable.set(true)
        model.query = "x"
        await waitUntil { model.isIndexUnavailable }
        #expect(model.results.isEmpty)
    }

    @Test func lateUnavailableReadCannotReplaceANewerReadyRead() async throws {
        let gate = QueryGate()
        let fresh = [IndexedPath(relativePath: "fresh.txt", basename: "fresh.txt")]
        let model = QuickOpenModel(performRead: { query in await gate.hold(query) })

        model.query = "old"
        await gate.waitUntilPending("old")
        let stale = try #require(model.pendingQueryForTesting)
        model.query = "new"
        await gate.waitUntilPending("new")
        await gate.release("new", with: fresh)
        await waitUntil { model.results == fresh && !model.isSearching }
        await gate.release("old", with: [], unavailable: true)
        await stale.value

        #expect(model.results == fresh)
        #expect(!model.isIndexUnavailable)
    }

    @Test func moveSelectionWrapsAroundInBothDirections() async throws {
        let tree = try TempTree(["a.txt", "b.txt"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = QuickOpenModel(index: index)
        model.refresh()
        await waitUntil { model.results.count == 2 }
        #expect(model.selectedIndex == 0)

        model.moveSelection(by: -1)
        #expect(model.selectedIndex == 1)

        model.moveSelection(by: 1)
        #expect(model.selectedIndex == 0)
    }

    @Test func moveSelectionOnAnEmptyResultListDoesNothing() async throws {
        let tree = try TempTree(["a.txt"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = QuickOpenModel(index: index)

        model.query = "nonexistent"
        await waitUntil { model.results.isEmpty && !model.isSearching }

        model.moveSelection(by: 1)
        #expect(model.selectedIndex == 0)
    }

    @Test func selectedResultReflectsTheCurrentSelectionIndex() async throws {
        let tree = try TempTree(["a.txt", "b.txt"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = QuickOpenModel(index: index)
        model.refresh()
        await waitUntil { model.results.count == 2 }

        model.moveSelection(by: 1)

        #expect(model.selectedResult?.path.relativePath == model.results[1].relativePath)
    }

    @Test func rebuiltIndexRejectsDisplayedRowEvenWhenTheSamePathReturns() async throws {
        let tree = try TempTree(["same.md"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = QuickOpenModel(index: index)
        model.refresh()
        await waitUntil { model.selectedResult != nil }
        let selected = try #require(model.selectedResult)
        let origin = QuickOpenOrigin(generation: 1, lexicalRoot: tree.root, accessRoot: tree.root)
        let originBox = QuickOpenOriginBox(origin)
        let gate = QuickOpenActionGate(index: index) { originBox.current }
        #expect(await gate.admit(selected, from: origin))

        await index.rebuild(root: tree.root)
        #expect(await !(gate.admit(selected, from: origin)))
        model.refresh()
        await waitUntil {
            model.selectedResult.map { $0.publishedGeneration != selected.publishedGeneration } ?? false
        }
        let refreshed = try #require(model.selectedResult)
        #expect(refreshed.path.relativePath == selected.path.relativePath)
        #expect(!model.select(selected))
        #expect(model.select(refreshed))
        #expect(await gate.admit(refreshed, from: origin))
    }

    @Test func rootSwitchDuringIndexAdmissionRejectsClickedRow() async {
        let oldRoot = URL(fileURLWithPath: "/tmp/quick-open-old")
        let newRoot = URL(fileURLWithPath: "/tmp/quick-open-new")
        let origin = QuickOpenOrigin(generation: 1, lexicalRoot: oldRoot, accessRoot: oldRoot)
        let originBox = QuickOpenOriginBox(origin)
        let pause = QuickOpenAdmissionPause()
        let gate = QuickOpenActionGate(
            indexAdmission: { _ in await pause.hold() },
            currentOrigin: { originBox.current }
        )
        let selected = QuickOpenModel.PresentedResult(
            path: IndexedPath(relativePath: "same.md", basename: "same.md"),
            publishedGeneration: 1,
            queryGeneration: 1
        )
        let action = Task { await gate.admit(selected, from: origin) }
        await pause.waitUntilPending()
        originBox.current = QuickOpenOrigin(generation: 2, lexicalRoot: newRoot, accessRoot: newRoot)
        await pause.resume(with: true)

        #expect(await !(action.value))
    }
}

@MainActor
private final class QuickOpenOriginBox {
    var current: QuickOpenOrigin?

    init(_ origin: QuickOpenOrigin) {
        current = origin
    }
}

private actor QuickOpenAdmissionPause {
    private var pending: CheckedContinuation<Bool, Never>?
    private var released: Bool?

    func hold() async -> Bool {
        if let released {
            return released
        }
        return await withCheckedContinuation { pending = $0 }
    }

    func waitUntilPending() async {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        while clock.now < deadline {
            if pending != nil {
                return
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
        Issue.record("Timed out waiting for Quick Open action admission")
    }

    func resume(with result: Bool) {
        released = result
        pending?.resume(returning: result)
        pending = nil
    }
}

/// A controllable stand-in for `WorkspaceFileIndex.query(_:limit:)`: each
/// distinct query string is held (via a real continuation, not a fixed
/// delay) until the test explicitly releases it with a chosen result,
/// letting a test force any completion order it wants — including one a
/// real single actor's own call-ordering guarantees could never produce.
private actor QueryGate {
    private var pending: [String: CheckedContinuation<QuickOpenModel.IndexRead, Never>] = [:]

    func hold(_ query: String) async -> QuickOpenModel.IndexRead {
        await withCheckedContinuation { pending[query] = $0 }
    }

    func release(_ query: String, with result: [IndexedPath], unavailable: Bool = false) {
        pending.removeValue(forKey: query)?.resume(returning: .init(paths: result, isUnavailable: unavailable))
    }

    /// Don't release a read until its continuation is installed.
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

/// The model publishes on the main actor. Bound the wait by a real deadline.
@MainActor
private func waitUntil(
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
    Issue.record("Timed out waiting for QuickOpenModel to settle")
}

private actor UnavailableFlag {
    private(set) var value = false
    func set(_ newValue: Bool) {
        value = newValue
    }
}
