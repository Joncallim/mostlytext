import AppKit
import TextSearch

/// Viewport-bounded Find match highlighting (EPIC-22 §6.14, Slice 5a).
/// Extracted from `EditorTextView.swift` to stay under its file-length
/// budget, matching the established per-drawing-pass extraction convention
/// (e.g. `EditorTextSystem+CommentToggle.swift`).
extension EditorTextView {
    /// Follows exactly the same bounded `enumerateTextLayoutFragments` walk
    /// and `textContainerInset` coordinate conversion `drawInvisibles`
    /// (`EditorTextView.swift`) already established — and was
    /// hostile-review-corrected for in PR #127, see that method's own doc
    /// comment — rather than re-deriving the geometry math independently:
    /// match count is unbounded (every occurrence in a document that could
    /// be many MB), so this must never touch layout outside the visible
    /// dirty rect. Drawn BEFORE `super.draw(_:)` in `draw(_:)` so the
    /// highlight sits behind the glyphs, like every comparable editor's own
    /// find highlighting, rather than obscuring the matched text.
    func drawFindHighlights(in dirtyRect: NSRect, layoutManager: NSTextLayoutManager) {
        guard !hasMarkedText(), !findMatches.isEmpty else { return }
        let inset = textContainerInset
        let containerOrigin = CGPoint(x: dirtyRect.origin.x - inset.width, y: dirtyRect.origin.y - inset.height)
        guard let startFragment = layoutManager.textLayoutFragment(for: containerOrigin) else { return }
        let containerDirtyMinY = dirtyRect.minY - inset.height
        let containerDirtyMaxY = dirtyRect.maxY - inset.height

        // Seek directly to the viewport, then walk the visible lines in order.
        let firstOffset = layoutManager.offset(
            from: layoutManager.documentRange.location, to: startFragment.rangeInElement.location
        )
        var matchCursor = findMatches.firstVisibleMatch(at: firstOffset)

        layoutManager.enumerateTextLayoutFragments(
            from: startFragment.rangeInElement.location,
            options: [.ensuresLayout]
        ) { fragment in
            let fragmentFrame = fragment.layoutFragmentFrame
            guard fragmentFrame.minY < containerDirtyMaxY else { return false }
            guard fragmentFrame.maxY > containerDirtyMinY else { return true }

            // `NSTextLineFragment.characterRange` is relative to the fragment's own
            // paragraph, not the document: every offset below is converted so a match
            // on line 3 is drawn on line 3 (and one at offset 0 only on line 1).
            let fragmentStart = layoutManager.offset(
                from: layoutManager.documentRange.location,
                to: fragment.rangeInElement.location
            )
            for lineFragment in fragment.textLineFragments {
                let localRange = lineFragment.characterRange
                let lineRange = NSRange(location: fragmentStart + localRange.location, length: localRange.length)
                while matchCursor < findMatches.count,
                      NSMaxRange(findMatches[matchCursor].range)
                      <= lineRange.location {
                    matchCursor += 1
                }
                var index = matchCursor
                while index < findMatches.count, findMatches[index].range.location < lineRange.upperBound {
                    defer { index += 1 }
                    let matchRange = findMatches[index].range
                    guard let intersection = lineRange.intersection(matchRange), intersection.length > 0 else {
                        continue
                    }
                    drawMatchHighlight(
                        intersection: intersection,
                        lineFragment: lineFragment,
                        fragmentFrame: fragmentFrame,
                        fragmentStart: fragmentStart,
                        isCurrent: index == currentFindMatchIndex
                    )
                }
            }
            return true
        }
    }

    private func drawMatchHighlight(
        intersection: NSRange,
        lineFragment: NSTextLineFragment,
        fragmentFrame: CGRect,
        fragmentStart: Int,
        isCurrent: Bool
    ) {
        let inset = textContainerInset
        let localStart = intersection.location - fragmentStart
        let startPoint = lineFragment.locationForCharacter(at: localStart)
        let endPoint = lineFragment.locationForCharacter(at: localStart + intersection.length)
        let rect = NSRect(
            x: fragmentFrame.minX + startPoint.x + inset.width,
            y: fragmentFrame.minY + lineFragment.typographicBounds.minY + inset.height,
            width: max(endPoint.x - startPoint.x, 1),
            height: lineFragment.typographicBounds.height
        )
        let color = isCurrent
            ? NSColor.systemOrange.withAlphaComponent(0.55)
            : NSColor.systemYellow.withAlphaComponent(0.35)
        color.setFill()
        NSBezierPath(rect: rect).fill()
    }
}
