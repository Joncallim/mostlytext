import AppKit

extension EditorTextSystem {
    /// Clip conversion gives text-view coordinates. Layout fragments start
    /// at the text container, which can sit a full viewport below that origin
    /// when scrolling past the end is enabled. Exclude blank space above it.
    func paragraphEdges(in clip: NSClipView) -> (top: CGPoint, bottom: CGPoint)? {
        let bounds = clip.bounds
        guard !bounds.isEmpty else { return nil }
        let origin = textView.textContainerOrigin.y
        var top = textView.convert(bounds.origin, from: clip)
        var bottom = textView.convert(NSPoint(x: bounds.minX, y: bounds.maxY), from: clip)
        top.y = max(0, top.y - origin)
        bottom.y -= origin
        guard bottom.y > top.y else { return nil }
        return (top, bottom)
    }

    /// The current paragraphs a bounded syntax request can colour.
    package func highlightViewport(limit: Int) -> NSRange? {
        highlightViewport(limit: limit) { visibleUTF16Range }
    }

    func highlightViewport(limit: Int, resolvingPoints: () -> NSRange?) -> NSRange? {
        let revision = editRevision
        let length = textView.textStorage?.length ?? 0
        guard limit > 0, length > 0 else { return nil }
        let visible: NSRange?
        if length > ContentHeightMeter.estimationThreshold {
            guard let scrollView else { return nil }
            let clip = scrollView.contentView
            let bounds = clip.bounds
            guard !bounds.isEmpty, editRevision == revision else { return nil }
            let measured = measuredParagraphs(in: clip, length: length, limit: limit)
            guard editRevision == revision, self.scrollView === scrollView else { return nil }
            visible = measured ?? resolvingPoints()
            guard scrollView.contentView === clip, clip.bounds == bounds,
                  self.scrollView === scrollView else { return nil }
        } else {
            visible = resolvingPoints()
        }
        guard editRevision == revision, let range = visible, range.length > 0, range.length <= limit else { return nil }
        return range
    }

    /// A point lookup can visit distant paragraphs after an edit, especially
    /// when the bottom of the clip is below the last line. Treat TextKit's
    /// last viewport as a hint only. Require actual layout at both edges or
    /// the final paragraph. Unknown geometry falls back to point lookup.
    private func measuredParagraphs(in clip: NSClipView, length: Int, limit: Int) -> NSRange? {
        let revision = editRevision
        guard let viewport = layoutManager.textViewportLayoutController.viewportRange,
              let admitted = admittedParagraphs(in: viewport, limit: limit),
              editRevision == revision else { return nil }
        guard let (top, bottom) = paragraphEdges(in: clip) else { return nil }
        let root = contentStorage.documentRange.location
        var start: Int?
        var result: NSRange?
        var count = 0
        layoutManager.enumerateTextLayoutFragments(from: viewport.location, options: [.ensuresLayout]) { fragment in
            count += 1
            guard revision == editRevision, fragment.state == .layoutAvailable else { return false }
            let frame = fragment.layoutFragmentFrame
            guard frame.height > 0 else { return false }
            if start == nil {
                // After reflow a single wrapped paragraph can span both
                // edges. Keep point lookup in that case so TextKit updates
                // hit testing for the bottom edge as well.
                guard frame.minY <= top.y, frame.maxY <= bottom.y else { return false }
                if frame.maxY <= top.y {
                    return count < admitted
                }
                start = contentStorage.offset(from: root, to: fragment.rangeInElement.location)
            }
            let end = contentStorage.offset(from: root, to: fragment.rangeInElement.endLocation)
            guard let start, start >= 0, end > start, end <= length, end - start <= limit else { return false }
            if frame.maxY > bottom.y || end == length {
                guard frame.minY <= bottom.y else { return false }
                result = NSRange(location: start, length: end - start)
                return false
            }
            return count < admitted
        }
        return result
    }

    /// Count all paragraphs before laying any out. A recent scroll can
    /// leave the viewport hint covering a large, now offscreen paragraph.
    private func admittedParagraphs(in viewport: NSTextRange, limit: Int) -> Int? {
        let root = contentStorage.documentRange.location
        let start = contentStorage.offset(from: root, to: viewport.location)
        let end = contentStorage.offset(from: root, to: viewport.endLocation)
        guard start >= 0, end > start, end - start <= limit else { return nil }

        var count = 0
        var next = start
        layoutManager.enumerateTextLayoutFragments(from: viewport.location, options: []) { fragment in
            let range = fragment.rangeInElement
            let lower = contentStorage.offset(from: root, to: range.location)
            let upper = contentStorage.offset(from: root, to: range.endLocation)
            guard lower == next, upper > lower, upper - start <= limit else { return false }
            next = upper
            count += 1
            return next < end && count < 128
        }
        return next >= end ? count : nil
    }
}
