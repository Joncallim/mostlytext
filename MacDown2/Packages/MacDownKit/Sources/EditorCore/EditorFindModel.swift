import FileCore
import Foundation
import Observation
import TextSearch

// MARK: - Current-document Find state (EPIC-22 §6.14, Slice 5a)

/// Pure find/navigate state for the current-document Find bar. Kept free of
/// any AppKit/SwiftUI/`NSTextView` knowledge so it is directly testable
/// without presenting UI, matching `CommandPaletteModel`'s own established
/// convention for a live, `@Observable` SwiftUI-bound model.
///
/// `TextSearchEngine.matches` itself is pure and stateless — it recomputes
/// the full match list from scratch on every call. This type owns the state
/// a Find bar needs ON TOP of that: the current query/`SearchOptions`, the
/// last-computed match list, which match is "current" for Find Next/
/// Previous, and the wrap-around navigation those two actions apply (§6.14:
/// `SearchOptions.wraps` is real but was, until this slice, consumed
/// nowhere — this is that first consumer).
///
/// This type never mutates live text and never scrolls or selects anything
/// itself — callers read `currentMatch` and act on it via
/// `EditorTextSystem`'s own existing `revealSelection(utf16Range:flash:animated:)`.
/// It also never recomputes `matches` on its own: `query`/`options` changes
/// do NOT auto-trigger a search, because this model has no access to the
/// live document text (that lives in whatever `EditorTextSystem` the Find
/// bar is attached to). Call `beginSearch(in:)` or `updateMatches(in:)`
/// whenever the query, options, or underlying document text changes.
@MainActor
@Observable
public final class EditorFindModel {
    // String's canonical equality can suppress the observation for a literal query edit.
    private var literalQuery: ExactTextFingerprint
    public var query: String {
        get { literalQuery.text }
        set { literalQuery = ExactTextFingerprint(newValue) }
    }

    public var options: SearchOptions
    public var replacementText = ""
    public private(set) var dismissedAnchor: Int?

    public var isActive = false {
        didSet {
            guard !isActive else { return }
            cancelPendingSearch()
            clearSearchDomain()
            pendingRevealNavigationToken = nil
            searchedInputs = nil
            searchedLineEnding = nil
            if let currentMatch {
                dismissedAnchor = currentMatch.range.location
            }
            currentIndex = nil
            matches = []
            error = nil
        }
    }

    /// Minted by an explicit user activation and consumed by the first
    /// mounted Find bar. A view remount (for example when returning from
    /// Preview Only) must refresh highlights without becoming a new
    /// navigation intent, and a delayed mount must not mint an intent after
    /// newer folder navigation has already happened.
    public var pendingRevealNavigationToken: UInt?

    public private(set) var matches: [SearchMatch] = []
    public private(set) var currentIndex: Int?
    /// Set when the last `updateMatches(in:)` call failed to compile or finish a regex
    /// query — surfaced by the Find bar as a visible diagnostic, per
    /// `SearchQueryError`'s own doc comment ("never silently fall back to a
    /// zero-result state").
    public private(set) var error: SearchQueryError?
    /// `true` while a search is in flight — surfaced by the Find bar so a
    /// slow (or pathological) query doesn't look like it silently did
    /// nothing while `updateMatches(in:)`'s own `Task.detached` is still
    /// running.
    public private(set) var isSearching = false

    /// Each request and dismissal retires its predecessor. Cancellation reduces
    /// work, and only the current generation can publish.
    @ObservationIgnored public private(set) var searchGeneration: UInt64 = 0
    private var searchTask: Task<SearchAnswer, Never>?

    private struct SearchAnswer: Sendable {
        let result: Result<[SearchMatch], SearchQueryError>
        let ending: LineEnding?
    }

    /// The dominant line ending of the text the current matches were computed
    /// against, used to adapt a multi-line replacement.
    private(set) var searchedLineEnding: LineEnding?
    private struct SearchInputs: Equatable {
        let query: ExactTextFingerprint
        let options: SearchOptions
        let domain: NSRange?
        let lost: Bool
        let text: ExactTextFingerprint
    }

    private var searchedInputs: SearchInputs?
    private var pendingInputs: SearchInputs?
    private var scopeText: ExactTextFingerprint?

    private func inputs(for text: String) -> SearchInputs {
        SearchInputs(query: literalQuery, options: options, domain: searchDomain,
                     lost: searchDomainLost, text: ExactTextFingerprint(text))
    }

    /// The range "In Selection" searches, retained across refreshes and
    /// remapped through Replace edits (#183 F03). It is sampled from the live
    /// selection only when a caller passes `selection` to `updateMatches`
    /// (Find opened with the option on, or the option turned on) — never
    /// re-sampled from the current selection, which Find itself changes to the
    /// current match or a caret. `nil` means the whole document.
    public private(set) var searchDomain: NSRange?
    /// `true` when the domain could no longer be tracked (undo/redo, whole-text
    /// replacement) — "In Selection" then matches nothing until re-established.
    public private(set) var searchDomainLost = false

    public init(query: String = "", options: SearchOptions = SearchOptions()) {
        literalQuery = ExactTextFingerprint(query)
        self.options = options
    }

    public var currentMatch: SearchMatch? {
        guard let currentIndex, matches.indices.contains(currentIndex) else { return nil }
        return matches[currentIndex]
    }

    public var matchCount: Int {
        matches.count
    }

    /// The current hit becomes the primary caret for Select All Matches.
    public var selectionSetForAllMatches: EditorSelectionSet? {
        guard !matches.isEmpty else { return nil }
        return EditorSelectionSet(ranges: matches.map(\.range), primaryIndex: currentIndex ?? 0)
    }

    /// Search the full text off-main and filter to the retained selection
    /// when present. Resolve the anchor to the first hit at or after it,
    /// wrapping to the start. Return false for a retired request.
    @discardableResult
    public func updateMatches(
        in text: String,
        selection: NSRange? = nil,
        preferringLocationNear anchor: Int? = nil
    ) async -> Bool {
        await beginSearch(in: text, selection: selection, preferringLocationNear: anchor).value
    }

    /// Reserve the generation in the requesting event. Delaying this until
    /// a Task starts would allow a closed and reopened bar to reuse a request.
    public func beginSearch(
        in text: String,
        selection: NSRange? = nil,
        preferringLocationNear anchor: Int? = nil
    ) -> Task<Bool, Never> {
        searchGeneration &+= 1
        let generation = searchGeneration
        updateSearchDomain(selection)
        let request = inputs(for: text)
        pendingInputs = request
        scopeText = searchDomain == nil ? nil : request.text
        let domain = options.searchesSelectionOnly ? searchDomain : nil
        let scopeLost = options.searchesSelectionOnly && searchDomainLost
        let query = query
        let options = options
        isSearching = true
        // A superseded search is cancelled outright (its regex checks for cancellation while backtracking), so rapid
        // edits cannot pile up unbounded regex work (#183 F08).
        searchTask?.cancel()
        let task = Task.detached(priority: .userInitiated) {
            let result = Self.search(text: text, query: query, options: options, domain: domain, scopeLost: scopeLost)
            let ending: LineEnding? = if case let .success(matches) = result, !matches.isEmpty, !Task.isCancelled {
                LineEndingProfile(detecting: text).dominantEnding
            } else {
                nil
            }
            return SearchAnswer(result: result, ending: ending)
        }
        searchTask = task
        return Task { [weak self] in
            let answer = await task.value
            guard let self, generation == searchGeneration else { return false }
            searchTask = nil
            pendingInputs = nil
            defer { isSearching = false }
            if case .failure(.cancelled) = answer.result {
                return false
            }
            guard request == inputs(for: text) else { return false }
            searchedLineEnding = answer.ending
            searchedInputs = request
            switch answer.result {
            case let .success(newMatches):
                matches = newMatches
                error = nil
            case let .failure(searchError):
                matches = []
                error = searchError
            }
            currentIndex = Self.nearestIndex(in: matches, to: anchor)
            return true
        }
    }

    private func updateSearchDomain(_ selection: NSRange?) {
        if !options.searchesSelectionOnly {
            searchDomain = nil
            searchDomainLost = false
        } else if let selection, selection.length > 0 {
            searchDomain = selection
            searchDomainLost = false
        }
    }

    /// A hidden editor may be replaced without any edit geometry. Never
    /// narrow an old selection to the last revealed match on remount.
    public func reconcileRemount(in text: String) {
        guard searchDomain != nil, scopeText != ExactTextFingerprint(text) else { return }
        noteTextChange(.untracked)
    }

    public func suspendView(in text: String) {
        if searchDomain != nil {
            scopeText = ExactTextFingerprint(text)
        }
        cancelPendingSearch()
    }

    /// A text-only SwiftUI refresh must not cancel a post-Replace request
    /// with the same inputs and a deliberate anchor after the inserted text.
    public func hasCurrentOrPendingSearch(in text: String) -> Bool {
        (isSearching ? pendingInputs : searchedInputs) == inputs(for: text)
    }

    public func matchesAreCurrent(forLiveText text: String) -> Bool {
        !isSearching && !searchDomainLost && searchedInputs == inputs(for: text)
    }

    /// Retires any search in flight (closing Find, evicting the document): the matcher is cancelled and a late result
    /// is discarded, so a dismissed bar never re-highlights or reselects and a pathological regex stops running.
    public func cancelPendingSearch() {
        searchGeneration &+= 1
        searchTask?.cancel()
        searchTask = nil
        pendingInputs = nil
        isSearching = false
    }

    /// The off-main search body. Always searches the FULL text, never a
    /// pre-sliced substring: `domain` only FILTERS the already-computed,
    /// full-document matches to ones fully inside it. Slicing first is
    /// boundary-unsafe for `isWholeWord` (the whole-word check only looks at
    /// characters inside whatever string it is given, so a match at the
    /// slice's own edge was wrongly reported as word-bounded — "precat and
    /// cat" with a selection starting after "pre"); filtering the correct
    /// full-text results is immune to that by construction.
    private nonisolated static func search(
        text: String,
        query: String,
        options: SearchOptions,
        domain: NSRange?,
        scopeLost: Bool
    ) -> Result<[SearchMatch], SearchQueryError> {
        do {
            guard !scopeLost else { return .success([]) }
            let found = try TextSearchEngine.matches(in: text, query: query, options: options)
            guard let domain else { return .success(found) }
            let fullLength = (text as NSString).length
            let location = max(0, min(domain.location, fullLength))
            let length = max(0, min(domain.length, fullLength - location))
            let end = location + length
            return .success(found.filter { $0.range.location >= location && NSMaxRange($0.range) <= end })
        } catch {
            return .failure(error)
        }
    }

    /// Forgets the retained domain (Find closed), so a later session samples afresh.
    public func clearSearchDomain() {
        scopeText = nil
        searchDomain = nil
        searchDomainLost = false
    }

    /// Keeps the retained search domain in step with a text change, whatever
    /// its origin (typing, Replace, a transform, a snippet, Convert Line
    /// Endings), so "In Selection" keeps meaning the range the user chose. A
    /// change with no edit geometry (undo/redo, whole-document replacement)
    /// makes the domain untrustworthy: it is dropped and the scope is reported
    /// lost — the search finds nothing until the user re-establishes it —
    /// rather than silently widening to the whole document.
    public func noteTextChange(_ change: EditorTextChange) {
        // A conversion changes the source even when length and selection
        // stay the same. Other notifications can follow a cancelled IME
        // composition with identical text and no replacement search.
        if case .lineEndings = change, isSearching {
            cancelPendingSearch()
        }
        guard options.searchesSelectionOnly, let domain = searchDomain else { return }
        switch change {
        case .untracked:
            loseSearchDomain()
        case let .lineEndings(mapping):
            guard let mapped = mapping.remap(domain) else {
                loseSearchDomain()
                return
            }
            searchDomain = mapped
        case let .edit(range, replacementLength):
            let delta = replacementLength - range.length
            let editEnd = NSMaxRange(range)
            // Formatting or pasting over a superset destroys both boundaries.
            // Only replacing the exact selection can keep all the new text in scope.
            if range != domain, range.location <= domain.location, editEnd >= NSMaxRange(domain) {
                loseSearchDomain()
                return
            }
            if editEnd <= domain.location {
                searchDomain = NSRange(location: max(0, domain.location + delta), length: domain.length)
            } else if range.location < NSMaxRange(domain) {
                let start = min(domain.location, range.location)
                let end = max(NSMaxRange(domain), editEnd) + delta
                searchDomain = NSRange(location: start, length: max(0, end - start))
            }
        }
    }

    private func loseSearchDomain() {
        cancelPendingSearch()
        matches = []
        currentIndex = nil
        scopeText = nil
        searchDomain = nil
        searchDomainLost = true
    }

    /// Moves to the next match, wrapping to the first if `options.wraps` and
    /// already at the last — or staying put (a no-op) at the boundary if
    /// wrap is disabled. Starting from no current match (a fresh search)
    /// goes to the first match. Returns the new `currentMatch`.
    @discardableResult
    public func findNext() -> SearchMatch? {
        advance(by: 1)
    }

    /// The reverse of `findNext()`: starting from no current match goes to
    /// the LAST match (not the first), matching every real editor's own
    /// "Find Previous with nothing selected yet" convention.
    @discardableResult
    public func findPrevious() -> SearchMatch? {
        advance(by: -1)
    }

    @discardableResult
    private func advance(by delta: Int) -> SearchMatch? {
        guard !matches.isEmpty else {
            currentIndex = nil
            return nil
        }
        guard let index = currentIndex else {
            currentIndex = delta > 0 ? 0 : matches.count - 1
            return currentMatch
        }
        let next = index + delta
        guard next < 0 || next >= matches.count else {
            currentIndex = next
            return currentMatch
        }
        guard options.wraps else {
            return currentMatch
        }
        currentIndex = next < 0 ? matches.count - 1 : 0
        return currentMatch
    }
}

private extension EditorFindModel {
    static func nearestIndex(in matches: [SearchMatch], to anchor: Int?) -> Int? {
        guard !matches.isEmpty else { return nil }
        guard let anchor else { return 0 }
        var lower = 0
        var upper = matches.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if matches[middle].range.location < anchor {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower == matches.count ? 0 : lower
    }
}
