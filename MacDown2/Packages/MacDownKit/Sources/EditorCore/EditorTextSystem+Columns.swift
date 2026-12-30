import AppKit

public extension EditorTextView {
    override func moveToBeginningOfDocument(_ sender: Any?) {
        let movement = KeyboardColumnMove(self, documentMove: true)
        super.moveToBeginningOfDocument(sender)
        movement?.revealDocumentEdge(in: self, atEnd: false)
    }

    override func moveToEndOfDocument(_ sender: Any?) {
        let movement = KeyboardColumnMove(self, documentMove: true)
        super.moveToEndOfDocument(sender)
        movement?.revealDocumentEdge(in: self, atEnd: true)
    }
}

/// Follow only the moving end of a single selection during the event
/// that changed it. The system holds this weakly until input, replacement
/// or navigation supersedes it, even for a scroll to the same position.
@MainActor
final class KeyboardColumnMove {
    private let system: EditorTextSystem
    private let window: NSWindow
    private let delegate: (any NSTextViewDelegate)?
    private let storage: NSTextStorage?
    private let previous: NSRange
    private let generation: UInt64
    private let revision: UInt64

    init?(_ view: EditorTextView, documentMove: Bool = false) {
        guard documentMove || view.isHorizontallyResizable, !view.hasMarkedText(),
              let system = view.owningSystem, !system.isDetachedFromEditorView,
              system.storedSelectionSet?.isMultiple != true, view.selectedRanges.count == 1,
              let window = view.window, window.firstResponder === view else { return nil }
        self.system = system
        self.window = window
        delegate = view.delegate
        storage = view.textStorage
        previous = view.selectedRange()
        generation = view.markedStorageGeneration
        revision = system.contentRevision
        system.columnMove = self
    }

    fileprivate func owns(_ view: NSTextView) -> Bool {
        guard let editor = view as? EditorTextView else { return false }
        return editor.owningSystem === system && editor.window === window &&
            editor.textStorage === storage && editor.delegate === delegate &&
            window.firstResponder === editor && !editor.hasMarkedText() &&
            editor.selectedRanges.count == 1 && system.storedSelectionSet?.isMultiple != true &&
            system.pendingExternalViewport == nil && system.sourceReveal == nil &&
            system.readingRequest == nil && system.pendingCaretJump == nil &&
            editor.markedStorageGeneration == generation && system.columnMove === self
    }

    /// A document command can finish laying out wrapped lines without
    /// another scroll notification. Follow the insertion AppKit chose,
    /// only while the original editor and revision still own the move.
    func revealDocumentEdge(in view: EditorTextView, atEnd: Bool) {
        defer {
            if system.columnMove === self {
                system.columnMove = nil
            }
        }
        guard owns(view), let length = storage?.length, length > 0 else { return }
        let target = NSRange(location: atEnd ? length : 0, length: 0)
        let selection = system.selectionSet
        guard selection.primaryRange == target, !selection.isMultiple,
              revision == system.contentRevision, owns(view) else { return }
        system.revealSource(target, restoring: selection, documentMove: true)
    }

    func reveal(in view: EditorTextView) {
        defer {
            if system.columnMove === self {
                system.columnMove = nil
            }
        }
        guard owns(view) else { return }
        let current = view.selectedRange()
        guard current != previous, current.location != NSNotFound, previous.location != NSNotFound else { return }
        // A modified arrow can cross the anchor in a single step. Either
        // prior endpoint can then be the lower bound of the new range.
        let movesRight = current.location == previous.location || current.location == NSMaxRange(previous)
        let offset = movesRight ? NSMaxRange(current) : current.location
        system.revealColumn(current, at: offset, owner: .keyboard(self))
    }
}

extension EditorTextSystem {
    enum ColumnOwner {
        case keyboard(KeyboardColumnMove)
        case session(EditorReadingRequest)
        case transaction(EditorSourceReveal)

        @MainActor
        func owns(_ system: EditorTextSystem, selection: NSRange) -> Bool {
            switch self {
            case let .keyboard(event):
                system.selectedRange == selection && event.owns(system.textView)
            case let .session(request):
                system.selectedRange == selection && system.readingRequest == request
            case let .transaction(reveal):
                // AppKit can report the first range while our primary is a later one.
                reveal.restoredSelection?.primaryRange == selection && system.ownsMountedReveal(reveal)
            }
        }
    }

    /// The fixed origin belongs to the unwrapped container. Its first
    /// line can start below a full pane of padding. A clip starting in
    /// that padding can still intersect the first paragraph.
    private func containsColumn(_ offset: Int, in clip: NSClipView, bounds: NSRect) -> Bool {
        guard !bounds.isEmpty else { return false }
        let rect = textView.convert(bounds, from: clip)
        let origin = textView.textContainerOrigin
        guard rect.maxY > origin.y else { return false }
        let top = CGPoint(x: 0, y: max(0, rect.minY - origin.y))
        let bottom = CGPoint(x: 0, y: rect.maxY - origin.y)
        if let visible = visibleParagraphs(from: top, to: bottom) {
            return visible.location <= offset && offset <= NSMaxRange(visible)
        }
        // A single long row can exceed the paragraph walk's UTF-16
        // budget when the clip ends below EOF. TextKit may still report
        // an empty viewport after measuring these rows. Inspect only
        // existing fragments and stop at the requested row or clip edge.
        guard let first = layoutManager.textLayoutFragment(for: top) else { return false }
        let start = contentStorage.documentRange.location
        var count = 0
        var found = false
        layoutManager.enumerateTextLayoutFragments(from: first.rangeInElement.location, options: []) { fragment in
            count += 1
            guard fragment.state == .layoutAvailable else { return false }
            let frame = fragment.layoutFragmentFrame
            guard frame.height > 0, frame.minY < bottom.y else { return false }
            let lower = contentStorage.offset(from: start, to: fragment.rangeInElement.location)
            let upper = contentStorage.offset(from: start, to: fragment.rangeInElement.endLocation)
            guard lower >= 0, lower <= offset else { return false }
            if offset < upper || offset == upper && upper == textView.textStorage?.length {
                found = frame.maxY > top.y
                return false
            }
            return count < 512 && frame.maxY < bottom.y
        }
        return found
    }

    /// A saved selection may be on a different page from the reader.
    /// Only a visible insertion row can justify moving sideways. The
    /// line numbers cover part of the clip, even when the clip starts at zero.
    func revealColumn(_ selection: NSRange, at offset: Int, owner: ColumnOwner) {
        guard offset >= 0, let length = textView.textStorage?.length, offset <= length,
              textView.isHorizontallyResizable, let scroll = scrollView,
              let window = textView.window else { return }
        let insertion = NSRange(location: offset, length: 0)
        let revision = editRevision
        let clip = scroll.contentView
        let bounds = clip.bounds
        var area = ColumnViewport(bounds: bounds, insets: clip.contentInsets, viewport: scroll.bounds)
        func ownsRequest(_ expected: NSRect? = nil) -> Bool {
            // Reading either side of the mount can finish pending native
            // scrolling. Only apply a measurement that survives both reads.
            if let expected, clip.bounds != expected {
                return false
            }
            return scroll.documentView === textView && scroll.contentView === clip &&
                area.matches(clip.contentInsets) && area.viewport == scroll.bounds &&
                (expected == nil || clip.bounds == expected) &&
                textView.window === window && scrollView === scroll && !isDetachedFromEditorView &&
                textView.isHorizontallyResizable && !textView.hasMarkedText() &&
                editRevision == revision && owner.owns(self, selection: selection)
        }
        guard ownsRequest(), containsColumn(offset, in: clip, bounds: bounds),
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
