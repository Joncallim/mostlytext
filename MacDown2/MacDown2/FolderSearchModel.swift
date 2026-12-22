import FileCore
import Foundation
import Observation
import TextSearch

/// Pure query/results logic for folder-wide search (EPIC-22 §6.16, Slice
/// 7b), kept free of any AppKit/SwiftUI presentation so it is directly
/// testable — mirrors `QuickOpenModel`'s own separation. One instance lives
/// for the lifetime of a window (`WindowController.folderSearchModel`),
/// the same way `workspaceFileIndex` does, rather than being recreated per
/// folder root — `setRoot(_:)` is called from the same place
/// `workspaceFileIndex.rebuild`/`.clear()` already are
/// (`WindowController+WorkspaceIndex.swift`).
///
/// Unlike `QuickOpenModel`'s single in-memory `WorkspaceFileIndex.query`
/// call, `WorkspaceSearchEngine.search` is a genuinely long-running,
/// streaming disk operation: a superseded search must not just have its
/// late RESULT discarded, it must be cancelled outright so it stops doing
/// real work. `generation` is bumped on every new query and on `setRoot`,
/// so a result that streams in after cancellation was requested — a real
/// race, since `Task.cancel()` and the engine's own next cooperative check
/// are never instantaneous — is discarded rather than appended, mirroring
/// `QuickOpenModel`'s own generation-guard discipline one layer further.
///
/// The injected `performSearch`'s `onMatch` stays `async`, not
/// fire-and-forget: awaiting the MainActor hop for each match (rather than
/// spawning a detached `Task` per match) is what preserves
/// `WorkspaceSearchEngine.search`'s own documented guarantee that it never
/// moves to the next file until the caller has fully processed the
/// current one. The `onMatch` closure literal passed at each call site is
/// itself annotated `@MainActor` (not just `async`): a plain `async`
/// closure touching this class's `@MainActor`-isolated stored properties
/// still needs an explicit hop, while a closure statically isolated to
/// `@MainActor` may read/write them directly and is still a valid
/// `@Sendable` value (a global-actor-isolated function is inherently safe
/// to hand across an isolation boundary, since invoking it always
/// re-enters that actor).
@MainActor
@Observable
final class FolderSearchModel {
    /// A row retains the exact search run that produced it. SwiftUI can keep
    /// an old button alive briefly after `results` changes; the button must
    /// not borrow the new run's folder when it is clicked.
    struct PresentedResult: Identifiable {
        let match: FolderSearchMatch
        let slot: Int
        let generation: Int
        let accessRoot: URL
        let lexicalRoot: URL

        var id: String {
            "\(generation):\(match.relativePath)"
        }
    }

    var query = "" {
        didSet { scheduleSearch() }
    }

    var scope = FolderSearchScope() {
        didSet { scheduleSearch() }
    }

    private(set) var results: [FolderSearchMatch] = []
    private(set) var presentedResults: [PresentedResult] = []
    private(set) var isSearching = false
    private(set) var outcome: FolderSearchOutcome?
    private(set) var root: URL?
    /// Retains the physical folder selected before a search and its replace
    /// review. A later path reuse cannot silently authorize a different root.
    @ObservationIgnored private(set) var publicationRoot: FileStoreRootAuthority?
    private(set) var rootUnavailable = false
    /// A display snapshot only. Opening or editing requires the controller's
    /// current root request and the index actor's publication checks.
    var indexState: WorkspaceFileIndex.State = .empty
    /// The folder as the user opened it (a symlink path stays a symlink path),
    /// used to name files that are opened from results so they carry the same
    /// identity as the same file opened from the sidebar; `root` is the
    /// physical access root searches read through (#183 F19).
    private(set) var lexicalRoot: URL?

    /// Replace in Folder (Slice 7c) state. Stored here because `@Observable`
    /// requires stored properties in the class body; the behavior lives in
    /// `FolderSearchModel+Replace.swift`.
    var replacement = "" {
        didSet { replacementDidChange() }
    }

    var isReplaceVisible = false {
        didSet {
            if !isReplaceVisible {
                replaceConfirmation = nil
            }
        }
    }

    var replaceConfirmation: FolderReplaceConfirmation?
    var isConfirmingReplace: Bool {
        replaceConfirmation != nil
    }

    var excludedPaths: Set<String> = [] {
        didSet { replaceConfirmation = nil }
    }

    var expandedPaths: Set<String> = []
    var previews: [String: ReplacementFilePreview] = [:]
    var isReplacing = false
    var replaceCompleted = 0
    var replaceTotal = 0
    var replaceSummary: FolderReplaceSummary?
    /// Consulted (on the main actor) immediately before each file is
    /// rewritten: a document open with unsaved edits must never be
    /// overwritten on disk. Assigned by `WindowController`, which knows the
    /// coordinator that can see every window's tabs.
    var hasUnsavedOpenDocument: @MainActor (URL) -> Bool = { _ in false }
    /// Called once for every file Replace in Folder rewrote. A rewrite publishes a new inode and creation date, which
    /// the Open Recent fingerprint rejects, so the entry for that file must follow it
    /// (`RecentFileDocuments.noteWrite`).
    var fileWasRewritten: @MainActor (FileRewrite) -> Void = { _ in }
    let performReplace: FolderReplaceRunner
    let performPreview: FolderReplacePreviewBuilder
    var replaceTask: Task<Void, Never>?
    /// Identifies the one Replace run allowed to publish; bumped whenever the
    /// run is retired (root change) so a late completion is discarded.
    var replaceGeneration = 0
    var previewGeneration = 0

    private struct Request: Sendable {
        let query: String
        let scope: FolderSearchScope
        let authority: FileStoreRootAuthority?
    }

    private let performSearch: @Sendable (
        URL,
        Request,
        @escaping @Sendable (FolderSearchMatch) async -> Void
    ) async -> FolderSearchOutcome
    /// Coalesce keystrokes before beginning actual disk I/O and regex
    /// matching. Opening a different root always skips the debounce.
    private let debounce: Duration
    // The engine still hands off each file in order. A SwiftUI List would
    // diff its whole tree for every file in a dense search. Show the first
    // file immediately and keep at most one delayed flush per burst.
    @ObservationIgnored private var activeReview: FolderReplaceSelection?
    @ObservationIgnored private var pathsInRun: Set<String> = []
    @ObservationIgnored private var pendingRows: [PresentedResult] = []
    @ObservationIgnored private var pendingExclusions: Set<String> = []
    @ObservationIgnored private var publicationTask: Task<Void, Never>?
    @ObservationIgnored private var publicationDelay: Duration = .milliseconds(100)
    private var generation = 0
    private var currentTask: Task<Void, Never>?

    init(
        index: WorkspaceFileIndex,
        debounce: Duration = .milliseconds(150)
    ) {
        let engine = WorkspaceSearchEngine()
        let replaceEngine = Self.makeReplaceEngine()
        performReplace = replaceEngine.run
        performPreview = replaceEngine.preview
        performSearch = { root, request, onMatch in
            guard let authority = request.authority else { return .indexUnavailable }
            return await engine.search(
                root: root,
                index: index,
                rootAuthority: authority,
                query: request.query,
                options: request.scope.options,
                filter: request.scope.filter,
                onMatch: onMatch
            )
        }
        self.debounce = debounce
    }

    /// Test-only seam: substitutes a caller-controlled search function for
    /// the real `WorkspaceSearchEngine.search` call, matching this
    /// project's established injectable-dependency shape (`QuickOpenModel`'s
    /// own `init(performQuery:)`) for testing actor-based async streaming
    /// work deterministically. `debounce` defaults to zero here (not the
    /// production 150ms) so tests built directly on this seam do not need
    /// to account for a delay they are not testing.
    init(
        performSearch: @escaping @Sendable (
            URL,
            String,
            @escaping @Sendable (FolderSearchMatch) async -> Void
        ) async -> FolderSearchOutcome,
        debounce: Duration = .zero,
        performReplace: FolderReplaceRunner? = nil,
        performPreview: FolderReplacePreviewBuilder? = nil,
        publicationDelay: Duration = .milliseconds(100)
    ) {
        self.publicationDelay = publicationDelay
        self.performSearch = { root, request, onMatch in
            await performSearch(root, request.query, onMatch)
        }
        self.debounce = debounce
        let real = Self.makeReplaceEngine()
        self.performReplace = performReplace ?? real.run
        self.performPreview = performPreview ?? real.preview
    }

    /// Sets (or clears) the folder root this model searches, cancelling any
    /// in-flight search and re-running the current query text (if any)
    /// against the new root — mirrors `WorkspaceFileIndex.rebuild(root:)`'s
    /// own "a query made while switching still sees a consistent result,
    /// never a mix of old and new" discipline, applied to the model's own
    /// query/results pair instead of the index's own snapshot.
    func setRoot(_ root: URL?, lexicalRoot: URL? = nil) {
        if root != self.root {
            retireReplaceRun()
            publicationRoot = root.flatMap { try? FileStoreRootAuthority(root: $0) }
        }
        if root == nil {
            indexState = .empty
        }
        self.root = root
        rootUnavailable = false
        self.lexicalRoot = root == nil ? nil : (lexicalRoot ?? root)
        let resumed = root != nil && root == activeReview?.root ? activeReview : nil
        scheduleSearch(debounced: false, reviewedIncludedResults: resumed)
    }

    /// A second automatic refresh may interrupt a partial result batch,
    /// even with Replace hidden. Keep earlier choices for unseen rows and
    /// apply any choices the user made to the already visible rows.
    private var reviewToKeep: FolderReplaceSelection? {
        guard let root else { return activeReview }
        guard activeReview != nil || isReplaceVisible || isConfirmingReplace || isReplacing
            || !excludedPaths.isEmpty else { return nil }
        return reviewedSelection(at: root, resuming: isSearching ? activeReview : nil)
    }

    /// A watcher can revoke the root's access scope without an explicit
    /// folder switch. Keep its terminal state distinct from an empty search;
    /// the access callback may fire twice while the tree tears down.
    func rootAccessWasRevoked(keepingReview: Bool = false) {
        indexState = .empty
        let review = keepingReview ? reviewToKeep : nil
        defer { activeReview = review }
        guard root != nil else { return }
        setRoot(nil)
        rootUnavailable = true
        if !query.isEmpty {
            outcome = .indexUnavailable
        }
    }

    /// A completed same-root index rebuild changes which files the current
    /// query may visit. Search again against that snapshot, including a failed
    /// rebuild so the user sees Folder Unavailable instead of stale matches.
    /// A Replace in Folder run already re-searches after it finishes and must
    /// keep its captured, explicitly confirmed plans until then.
    func indexDidRefresh(root refreshedRoot: URL) {
        guard root == refreshedRoot, !query.isEmpty, !isReplacing else { return }
        // A background refresh must never turn a file the user excluded into
        // an included write target. Retain inclusion only for a result whose
        // path and reviewed revision still match; new or changed results start
        // excluded until the user chooses them. The old confirmation closes.
        scheduleSearch(debounced: false, keepingReplaceSummary: true, reviewedIncludedResults: reviewToKeep)
    }

    func scheduleSearch(
        debounced: Bool = true,
        keepingReplaceSummary: Bool = false,
        reviewedIncludedResults: FolderReplaceSelection? = nil
    ) {
        generation += 1
        let thisGeneration = generation
        currentTask?.cancel()
        currentTask = nil
        discardBatch()
        activeReview = reviewedIncludedResults
        pathsInRun.removeAll(keepingCapacity: true)
        results = []
        presentedResults = []
        outcome = nil
        resetReplaceReview(keepingSummary: keepingReplaceSummary)

        let request = Request(query: query, scope: scope, authority: publicationRoot)
        guard let root, !request.query.isEmpty else {
            isSearching = false
            if rootUnavailable, !request.query.isEmpty {
                outcome = .indexUnavailable
            }
            return
        }
        isSearching = true
        let lexicalRoot = lexicalRoot ?? root

        currentTask = Task { [weak self] in
            guard let self else { return }
            if debounced, debounce > .zero {
                do {
                    try await Task.sleep(for: debounce)
                } catch {
                    return // cancelled during the debounce window
                }
                guard generation == thisGeneration else { return }
            }
            let searchOutcome = await performSearch(root, request) { @MainActor [weak self] match in
                guard let self, generation == thisGeneration, isSearching else { return }
                receive(match, root: root, lexicalRoot: lexicalRoot)
            }
            guard generation == thisGeneration else { return }
            publishBatch()
            outcome = searchOutcome
            isSearching = false
        }
    }
}

private extension FolderSearchModel {
    func receive(_ match: FolderSearchMatch, root: URL, lexicalRoot: URL) {
        guard pathsInRun.insert(match.relativePath).inserted else {
            refuseAmbiguousPaths()
            return
        }
        if let activeReview, !activeReview.includes(match) {
            pendingExclusions.insert(match.relativePath)
        }
        enqueue(PresentedResult(
            match: match,
            slot: presentedResults.count + pendingRows.count,
            generation: generation,
            accessRoot: root,
            lexicalRoot: lexicalRoot
        ))
    }

    /// String equality groups canonically equivalent names. A filesystem
    /// can still expose distinct files. Never let two entries share a row,
    /// checkbox, preview or write plan. Late emissions are generation gated.
    private func refuseAmbiguousPaths() {
        generation += 1
        currentTask?.cancel()
        currentTask = nil
        discardBatch()
        presentedResults = []
        results = []
        resetReplaceReview(keepingSummary: true)
        outcome = .indexUnavailable
        isSearching = false
    }

    private func enqueue(_ row: PresentedResult) {
        pendingRows.append(row)
        if presentedResults.isEmpty || pendingRows.count >= 256 {
            publishBatch()
        } else if publicationTask == nil {
            let delay = publicationDelay
            let expected = row.generation
            publicationTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, generation == expected else { return }
                publicationTask = nil
                publishBatch()
            }
        }
    }

    private func publishBatch() {
        guard !pendingRows.isEmpty else { return }
        if !pendingExclusions.isEmpty {
            excludedPaths.formUnion(pendingExclusions)
        }
        results.append(contentsOf: pendingRows.map(\.match))
        presentedResults.append(contentsOf: pendingRows)
        discardBatch()
    }

    private func discardBatch() {
        publicationTask?.cancel()
        publicationTask = nil
        pendingRows.removeAll(keepingCapacity: true)
        pendingExclusions.removeAll(keepingCapacity: true)
    }
}

extension FolderSearchModel {
    func isCurrentResult(_ result: PresentedResult) -> Bool {
        generation == result.generation
            && root == result.accessRoot
            && (lexicalRoot ?? root) == result.lexicalRoot
            && presentedResults.indices.contains(result.slot)
            && presentedResults[result.slot].match == result.match
    }
}
