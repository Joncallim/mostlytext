import AppKit

/// Follow only the moving end of a single selection during the event
/// that changed it. Do not retain a request after AppKit returns.
@MainActor
struct KeyboardColumnMove {
    private let system: EditorTextSystem
    private let window: NSWindow
    private let delegate: (any NSTextViewDelegate)?
    private let storage: NSTextStorage?
    private let previous: NSRange

    init?(_ view: EditorTextView) {
        guard view.isHorizontallyResizable, !view.hasMarkedText(),
              let system = view.owningSystem, !system.isDetachedFromEditorView,
              system.storedSelectionSet?.isMultiple != true, view.selectedRanges.count == 1,
              let window = view.window, window.firstResponder === view else { return nil }
        self.system = system
        self.window = window
        delegate = view.delegate
        storage = view.textStorage
        previous = view.selectedRange()
    }

    func reveal(in view: EditorTextView) {
        guard view.owningSystem === system, view.window === window,
              view.textStorage === storage, view.delegate === delegate,
              window.firstResponder === view, !view.hasMarkedText(),
              system.readingRequest == nil, system.pendingCaretJump == nil,
              system.storedSelectionSet?.isMultiple != true, view.selectedRanges.count == 1 else { return }
        let current = view.selectedRange()
        guard current != previous, current.location != NSNotFound else { return }
        let offset = current.location == previous.location ? NSMaxRange(current) : current.location
        system.revealColumn(current, at: offset, request: nil)
    }
}

extension EditorTextSystem {
    /// The fixed origin belongs to the unwrapped container. Its first
    /// line can start below a full pane of padding. A clip starting in
    /// that padding can still intersect the first paragraph.
    private func paragraphsForColumn(in clip: NSClipView, bounds: NSRect) -> NSRange? {
        guard !bounds.isEmpty else { return nil }
        let rect = textView.convert(bounds, from: clip)
        let origin = textView.textContainerOrigin
        guard rect.maxY > origin.y else { return nil }
        let top = CGPoint(x: 0, y: max(0, rect.minY - origin.y))
        let bottom = CGPoint(x: 0, y: rect.maxY - origin.y)
        return visibleParagraphs(from: top, to: bottom)
    }

    /// A saved selection may be on a different page from the reader.
    /// Only a visible insertion row can justify moving sideways. The
    /// line numbers cover part of the clip, even when the clip starts at zero.
    func revealColumn(_ selection: NSRange, at offset: Int, request: EditorReadingRequest?) {
        guard offset >= 0, let length = textView.textStorage?.length, offset <= length,
              textView.isHorizontallyResizable, let scroll = scrollView,
              let window = textView.window else { return }
        let insertion = NSRange(location: offset, length: 0)
        let revision = editRevision
        let clip = scroll.contentView
        let bounds = clip.bounds
        var area = ColumnViewport(bounds: bounds, insets: clip.contentInsets, viewport: scroll.bounds)
        func ownsRequest(_ expected: NSRect? = nil) -> Bool {
            scroll.documentView === textView && scroll.contentView === clip &&
                area.matches(clip.contentInsets) && (expected == nil || clip.bounds == expected) &&
                area.viewport == scroll.bounds &&
                textView.window === window && scrollView === scroll && !isDetachedFromEditorView &&
                textView.isHorizontallyResizable && !textView.hasMarkedText() && selectedRange == selection &&
                editRevision == revision && readingRequest == request &&
                (request != nil || (window.firstResponder === textView && textView.selectedRanges.count == 1 &&
                        storedSelectionSet?.isMultiple != true && pendingCaretJump == nil))
        }
        guard ownsRequest(), let visible = paragraphsForColumn(in: clip, bounds: bounds),
              visible.location <= offset, offset <= NSMaxRange(visible),
              ownsRequest(), let caret = insertionRect(insertion, in: scroll),
              var target = area.target(for: caret), ownsRequest(bounds) else { return }
        // The initial document frame can be narrower than the first
        // measured row. Give the clip room to reach that row, using
        // existing layout only and at most half a pane beyond the caret.
        let measured = layoutManager.usageBoundsForTextContainer.maxX + textView.textContainerInset.width * 2
        let needed = min(target.maxX, ceil(max(caret.minX + 1, measured)))
        let frame = textView.frame
        var settled = bounds
        if needed.isFinite, needed > frame.width {
            guard ownsRequest(bounds) else { return }
            textView.frame.size.width = needed
            settled = clip.bounds
            let current = ColumnViewport(bounds: settled, insets: clip.contentInsets, viewport: scroll.bounds)
            guard textView.frame.width > frame.width,
                  area.permits(current, style: scroll.scrollerStyle, height: frame.height,
                               newHeight: textView.frame.height, scale: window.backingScaleFactor) else { return }
            area = current
            if settled.size != bounds.size {
                target.size = settled.size
                guard ownsRequest(settled), insertionRect(insertion, in: scroll) == caret else { return }
            }
        }
        guard ownsRequest(settled) else { return }
        let constrained = clip.constrainBoundsRect(target)
        guard ownsRequest(settled) else { return }
        clip.scroll(to: NSPoint(x: constrained.minX, y: bounds.minY))
        if ownsRequest() {
            scroll.reflectScrolledClipView(clip)
        }
    }
}

/// Geometry measured before a column is revealed. A change inside
/// the synchronous width setter is valid only if the reading area survives.
private struct ColumnViewport {
    let bounds: NSRect
    let insets: NSEdgeInsets
    let viewport: NSRect

    func target(for caret: NSRect) -> NSRect? {
        // The raw clip can include the permanent bars and the ruler.
        guard caret.height > 0, caret.minX.isFinite,
              caret.midY >= bounds.minY + max(0, insets.top),
              caret.midY < bounds.maxY - max(0, insets.bottom) else { return nil }
        let column = caret.minX
        let left = max(0, insets.left)
        let width = bounds.width - left - max(0, insets.right)
        guard width > 0, column < bounds.minX + left || column >= bounds.minX + left + width else { return nil }
        var target = bounds
        target.origin.x = max(-left, column - left - width / 2)
        return target
    }

    func matches(_ current: NSEdgeInsets) -> Bool {
        insets.left == current.left && insets.right == current.right &&
            insets.top == current.top && insets.bottom == current.bottom
    }

    func permits(_ next: Self, style: NSScroller.Style, height: CGFloat,
                 newHeight: CGFloat, scale: CGFloat) -> Bool {
        guard viewport == next.viewport, bounds.minX == next.bounds.minX else { return false }
        if bounds.size == next.bounds.size {
            guard height == newHeight, matches(next.insets) else { return false }
            // AppKit can round a fractional origin through the opposite
            // edge of a flipped document. Accept just that one pixel.
            let edge = height - bounds.minY
            let shift = (height - next.bounds.minY) - edge
            return shift == 0 || (edge * scale != (edge * scale).rounded() && shift * scale == 1)
        }

        // Both permanent bars moved inside the clip. Its extra space
        // exactly matches the new trailing insets. The document height
        // can change from an estimate, so the caller rechecks the caret.
        let current = next.insets
        return style == .legacy && bounds.minY == next.bounds.minY &&
            insets.left == current.left && insets.top == current.top &&
            insets.right == 0 && insets.bottom == 0 && current.right > 0 && current.bottom > 0 &&
            bounds.width + current.right == next.bounds.width &&
            bounds.height + current.bottom == next.bounds.height
    }
}
