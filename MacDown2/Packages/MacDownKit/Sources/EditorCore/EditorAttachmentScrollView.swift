import AppKit

final class EditorAttachmentScrollView: NSScrollView {
    var onWindowChange: (() -> Void)?

    /// If a temporary expansion clamped a reader near the bottom, the
    /// matching contraction should restore their top, not reveal the caret.
    private struct ClampedReader {
        let top: CGFloat
        let viewport: NSRect
        let revision: UInt64
    }

    private var reader: ClampedReader?
    private var resizeGeneration: UInt64 = 0

    private var needsInitialAlignment = true

    /// The line numbers can cover the left part of the clip. At x = 0
    /// the beginning of each unwrapped line is then hidden underneath
    /// them. Use the real inset at first layout and leave every later
    /// horizontal position, including a deliberate return to zero, alone.
    override func layout() {
        super.layout()
        guard needsInitialAlignment, rulersVisible, !contentView.bounds.isEmpty else { return }
        needsInitialAlignment = false
        let clip = contentView
        guard hasHorizontalScroller, let view = documentView as? EditorTextView,
              view.isHorizontallyResizable, clip.bounds.minX == 0, clip.contentInsets.left > 0 else { return }
        clip.scroll(to: NSPoint(x: -clip.contentInsets.left, y: clip.bounds.minY))
        reflectScrolledClipView(clip)
    }

    func cancelResizeCorrection() {
        resizeGeneration &+= 1
        reader = nil
    }

    func selectionDidChange(in view: NSTextView) {
        // AppKit can repeat an unchanged selection while the clip tiles.
        // Explicit navigation already cancels even at the same coordinates.
        if !hasActiveEnd(view) {
            cancelResizeCorrection()
        }
    }

    override func viewDidMoveToWindow() {
        cancelResizeCorrection()
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            self?.onWindowChange?()
        }
    }

    /// While the document counts are pending, a two-row status bar can
    /// temporarily fit on one row. AppKit clamps the top on expansion and
    /// leaves it there on contraction, clipping the active end of the text.
    override func setFrameSize(_ newSize: NSSize) {
        let oldSize = frame.size
        guard newSize != oldSize else {
            super.setFrameSize(newSize)
            return
        }
        let previous = reader
        cancelResizeCorrection()
        let generation = resizeGeneration
        guard newSize.width == oldSize.width, newSize.height > 0, oldSize.height > 0,
              let view = documentView as? EditorTextView, let system = view.owningSystem,
              ownsActiveEnd(view, system)
        else {
            super.setFrameSize(newSize)
            return
        }
        let revision = system.editRevision
        let clip = contentView
        let prior = clip.bounds
        let end = view.frame.maxY
        super.setFrameSize(newSize)

        /// Tiling and constraining the clip can synchronously navigate, even
        /// to the same coordinates, or replace the document entirely.
        func isCurrent() -> Bool {
            frame.size == newSize && contentView === clip && documentView === view &&
                ownsActiveEnd(view, system) && system.editRevision == revision &&
                generation == resizeGeneration
        }

        let current = clip.bounds
        guard current.height > 0, current.width == prior.width, isCurrent() else { return }
        var held = previous.flatMap { anchor in
            anchor.revision == revision && anchor.viewport.size == prior.size &&
                samePosition(anchor.viewport, prior) ? anchor.top : nil
        }
        if current.height > prior.height, end > prior.maxY + 0.5, held == nil {
            held = max(0, prior.minY)
        }
        // AppKit can pass through a page that fits, or through the exact
        // scroll limit, before reaching the final height. Keep the reader's
        // top while it is indistinguishable from that limit.
        defer {
            let visible = clip.bounds
            if let held, visible.maxY + 0.5 >= view.frame.maxY, isCurrent() {
                reader = ClampedReader(top: held, viewport: visible, revision: revision)
            }
        }
        guard current.height < prior.height, samePosition(prior, current),
              let desired = held ?? endOffset(prior: prior, current: current, end: end, view: view),
              desired > current.minY else { return }
        let bounds = current.offsetBy(dx: 0, dy: desired - current.minY)
        let targetY = clip.constrainBoundsRect(bounds).minY
        guard targetY > current.minY, clip.bounds == current, isCurrent() else { return }
        clip.scroll(to: NSPoint(x: current.minX, y: targetY))
        if contentView === clip, documentView === view {
            reflectScrolledClipView(clip)
        }
    }

    private func samePosition(_ first: NSRect, _ second: NSRect) -> Bool {
        // The top inset can appear and disappear during the same resize.
        first.minX == second.minX && abs(max(0, first.minY) - max(0, second.minY)) <= 0.5
    }

    private func endOffset(
        prior: NSRect, current: NSRect, end: CGFloat, view: EditorTextView
    ) -> CGFloat? {
        guard end <= prior.maxY + 0.5 else { return nil }
        // Previously fitting pages have a padded frame. Use its actual
        // post-tile edge, even when an edit invalidated the height meter.
        let edge = prior.minY <= 0 ? min(prior.maxY, view.frame.maxY) : prior.maxY
        return edge - current.height
    }

    private func ownsActiveEnd(_ view: EditorTextView, _ system: EditorTextSystem) -> Bool {
        guard window?.firstResponder === view, view.owningSystem === system, system.scrollView === self,
              system.canApplyCommandEdit, !system.isApplyingMultiRangeTransaction,
              !system.isRestoringReadingPosition, system.pendingExternalViewport == nil,
              system.pendingScrollOffset == nil, system.sourceReveal == nil, system.pendingCaretJump == nil,
              system.redrawAnchor == nil else { return false }
        return hasActiveEnd(view)
    }

    private func hasActiveEnd(_ view: NSTextView) -> Bool {
        guard let length = view.textStorage?.length, length > 0 else { return false }
        if view.selectedRanges.count == 1, view.selectedRange() == NSRange(location: length, length: 0) {
            return true
        }
        // Undo can restore several words with the last one as primary.
        // AppKit reports the first native range. Use the editor's primary
        // only while the live selection still represents those matches.
        guard let system = (view as? EditorTextView)?.owningSystem,
              let saved = system.storedSelectionSet, saved.isMultiple,
              saved.primaryRange.upperBound == length else { return false }
        return system.selectionSet == saved
    }
}
