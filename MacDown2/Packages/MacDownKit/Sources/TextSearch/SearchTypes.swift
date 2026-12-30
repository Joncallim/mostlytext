import Foundation

public struct SearchOptions: Sendable, Equatable {
    public var isRegex: Bool
    public var isCaseSensitive: Bool
    public var isWholeWord: Bool
    /// Whether "find next"/"find previous" navigation should wrap around at
    /// the start/end of the searched buffer. `TextSearchEngine.matches`
    /// itself always returns every match regardless of this flag — wrap
    /// behaviour is a stepping/navigation concern the Slice 5 UI layer
    /// applies on top of the full match list, not something the bulk-match
    /// call needs to know about.
    public var wraps: Bool
    /// The editor supplies its retained selection separately, in full
    /// document coordinates. Whole-word checks need the text outside it.
    /// The single-buffer and folder APIs without an explicit range always
    /// search the entire buffer.
    public var searchesSelectionOnly: Bool

    public init(
        isRegex: Bool = false,
        isCaseSensitive: Bool = false,
        isWholeWord: Bool = false,
        wraps: Bool = true,
        searchesSelectionOnly: Bool = false
    ) {
        self.isRegex = isRegex
        self.isCaseSensitive = isCaseSensitive
        self.isWholeWord = isWholeWord
        self.wraps = wraps
        self.searchesSelectionOnly = searchesSelectionOnly
    }
}

public enum SearchQueryError: Error, Equatable, Sendable {
    /// A regex query that failed to compile. Carries a localized,
    /// user-presentable message (from `NSRegularExpression`'s own
    /// diagnostic) — a caller must surface this as a visible diagnostic,
    /// never silently fall back to a zero-result state.
    case invalidRegex(String)
    /// The search was cancelled (superseded, or its owner went away) before it
    /// finished. Whatever it had found is partial and must never be presented
    /// as a complete result (#183 F08).
    case cancelled
    /// ICU spent the allotted time matching a regex. Any matches found so far
    /// are partial and must not authorize a complete search or replacement.
    case timedOut
}

/// One match in whatever buffer was searched. `range` is UTF-16, in the
/// coordinates of the `text` that was passed to `TextSearchEngine.matches`.
public struct SearchMatch: Sendable, Equatable {
    public let range: NSRange

    public init(range: NSRange) {
        self.range = range
    }
}
