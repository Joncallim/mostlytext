import Foundation
import Observation
import TextSearch

/// Pure query/selection logic for Quick Open (EPIC-22 §6.15, Slice 6b),
/// kept free of any AppKit/SwiftUI presentation so it is directly testable
/// without presenting UI — mirrors `CommandPaletteModel`'s same separation.
///
/// Unlike `CommandPaletteModel`'s `applyFilter()`, which is synchronous,
/// pure in-memory filtering, `WorkspaceFileIndex.query(_:limit:)` is an
/// actor call: querying it is `async`, so `query`'s own `didSet` cannot
/// filter synchronously the way the palette's does. Each edit cancels
/// obsolete work. The generation check also rejects late replies from
/// reads that were already completing when they were cancelled.
@MainActor
@Observable
final class QuickOpenModel {
    struct IndexRead: Sendable {
        let paths: [IndexedPath]
        let isUnavailable: Bool
        let publishedGeneration: UInt64

        init(paths: [IndexedPath], isUnavailable: Bool, publishedGeneration: UInt64 = 0) {
            self.paths = paths
            self.isUnavailable = isUnavailable
            self.publishedGeneration = publishedGeneration
        }
    }

    /// A displayed row bound to the index publication that produced it.
    /// The action path checks this token again after its actor hop.
    struct PresentedResult: Sendable, Equatable {
        let path: IndexedPath
        let publishedGeneration: UInt64
        let queryGeneration: Int
    }

    var query = "" {
        didSet {
            // SwiftUI may write the field's unchanged value again while
            // submitting. That must not invalidate the selected row token.
            if query != oldValue {
                scheduleQuery()
            }
        }
    }

    private(set) var results: [IndexedPath] = []
    private(set) var selectedIndex = 0
    private(set) var isSearching = false
    /// True when the workspace index failed (its folder vanished or became
    /// unreadable) rather than the query merely matching nothing (#183 F18).
    private(set) var isIndexUnavailable = false
    private var resultsPublishedGeneration: UInt64 = 0

    private let performRead: @Sendable (String) async -> IndexRead
    private var queryGeneration = 0
    @ObservationIgnored private var queryTask: Task<Void, Never>?
    @ObservationIgnored private var isClosed = false

    /// `recentRelativePaths` implements issue #112's "Recent-file history
    /// feeds Quick Open ranking" (Slice 6c) — computed once by the caller
    /// (`QuickOpenPanel.init`, from `RecentFileDocuments.relativePaths(under:)`)
    /// at panel-open time, not re-read live for the panel's whole lifetime:
    /// a short-lived filtering session has no real staleness concern, and
    /// `WorkspaceFileIndex.query` itself already has no other reason to
    /// accept live, ongoing state.
    init(index: WorkspaceFileIndex, recentRelativePaths: Set<String> = []) {
        performRead = { query in
            let snapshot = await index.querySnapshot(query, limit: 100, recentRelativePaths: recentRelativePaths)
            if case .failed = snapshot.state {
                return IndexRead(
                    paths: snapshot.paths,
                    isUnavailable: true,
                    publishedGeneration: snapshot.publishedGeneration
                )
            }
            return IndexRead(
                paths: snapshot.paths,
                isUnavailable: false,
                publishedGeneration: snapshot.publishedGeneration
            )
        }
    }

    /// Tests can hold reads and return a cancelled query after a newer
    /// result has been published, regardless of the index actor's scheduling.
    init(performRead: @escaping @Sendable (String) async -> IndexRead) {
        self.performRead = performRead
    }

    /// Lets tests await the exact old task even after a replacement or close.
    var pendingQueryForTesting: Task<Void, Never>? {
        queryTask
    }

    deinit {
        queryTask?.cancel()
    }

    /// Each opening has its own model. A delayed submission can still
    /// request a refresh after the panel and its origin have closed.
    func close() {
        isClosed = true
        queryGeneration += 1
        queryTask?.cancel()
        queryTask = nil
        results = []
        selectedIndex = 0
        isSearching = false
    }

    /// Populate the panel on first appearance or refresh after a rejected row.
    func refresh() {
        scheduleQuery()
    }

    private func scheduleQuery() {
        guard !isClosed else { return }
        queryTask?.cancel()
        queryGeneration += 1
        let generation = queryGeneration
        let currentQuery = query
        isSearching = true
        queryTask = Task { [weak self, performRead] in
            guard !Task.isCancelled else { return }
            let read = await performRead(currentQuery)
            guard let self, generation == queryGeneration else { return }
            queryTask = nil
            results = read.paths
            isIndexUnavailable = read.isUnavailable
            resultsPublishedGeneration = read.publishedGeneration
            selectedIndex = results.isEmpty ? 0 : min(selectedIndex, results.count - 1)
            isSearching = false
        }
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        let count = results.count
        selectedIndex = ((selectedIndex + delta) % count + count) % count
    }

    /// The row Return/click would open. `nil` while a newer query is still
    /// pending: until its response lands, `results` belong to the PREVIOUS
    /// query, and acting on one would open a file the user's current text no
    /// longer asks for (#183 F19).
    var selectedResult: PresentedResult? {
        guard !isSearching, let path = results[safe: selectedIndex] else { return nil }
        return PresentedResult(
            path: path,
            publishedGeneration: resultsPublishedGeneration,
            queryGeneration: queryGeneration
        )
    }
}

/// The exact window/root request behind a Quick Open panel. The panel closes
/// on root changes, and this value independently guards asynchronous opens.
struct QuickOpenOrigin: Equatable, Sendable {
    let generation: UInt
    let lexicalRoot: URL
    let accessRoot: URL
}

/// Checks both the displayed index publication and the origin folder after
/// the index actor hop. The injected admission closure lets a test pause at
/// that hop and force a root switch before the final identity check.
@MainActor
struct QuickOpenActionGate {
    private let indexAdmission: @Sendable (QuickOpenModel.PresentedResult) async -> Bool
    private let currentOrigin: @MainActor () -> QuickOpenOrigin?

    init(index: WorkspaceFileIndex, currentOrigin: @escaping @MainActor () -> QuickOpenOrigin?) {
        indexAdmission = { result in
            await index.isActionable(result.path, publishedGeneration: result.publishedGeneration)
        }
        self.currentOrigin = currentOrigin
    }

    init(
        indexAdmission: @escaping @Sendable (QuickOpenModel.PresentedResult) async -> Bool,
        currentOrigin: @escaping @MainActor () -> QuickOpenOrigin?
    ) {
        self.indexAdmission = indexAdmission
        self.currentOrigin = currentOrigin
    }

    func isCurrent(_ origin: QuickOpenOrigin) -> Bool {
        currentOrigin() == origin
    }

    func admit(_ result: QuickOpenModel.PresentedResult, from origin: QuickOpenOrigin) async -> Bool {
        guard isCurrent(origin), await indexAdmission(result) else { return false }
        return isCurrent(origin)
    }
}
