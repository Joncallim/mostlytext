import AppKit

extension EditorTextSystem {
    /// The current paragraphs a bounded syntax request can colour.
    package func highlightViewport(limit: Int) -> NSRange? {
        highlightViewport(limit: limit) { visibleUTF16Range }
    }

    func highlightViewport(limit: Int, resolvingPoints: () -> NSRange?) -> NSRange? {
        guard let range = resolvingPoints(), range.length > 0, range.length <= limit else { return nil }
        return range
    }
}
