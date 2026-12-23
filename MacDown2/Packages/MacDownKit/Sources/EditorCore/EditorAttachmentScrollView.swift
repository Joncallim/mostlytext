import AppKit

final class EditorAttachmentScrollView: NSScrollView {
    var onWindowChange: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            self?.onWindowChange?()
        }
    }

    /// Recomputing status counts can briefly give the editor space for
    /// another row. AppKit moves the top when the viewport grows at the
    /// document end, then keeps that adjusted top when the space is taken
    /// back. Preserve only a focused insertion already pinned to that edge.
    override func setFrameSize(_ newSize: NSSize) {
        let oldSize = frame.size
        guard newSize.width == oldSize.width, newSize.height > 0, newSize.height < oldSize.height,
              let view = documentView as? EditorTextView, let system = view.owningSystem,
              ownsEndInsertion(view, system)
        else {
            super.setFrameSize(newSize)
            return
        }
        let revision = system.editRevision
        let clip = contentView
        let prior = clip.bounds
        let end = view.frame.maxY
        super.setFrameSize(newSize)

        // Tiling can synchronously move, detach, or replace this document.
        let current = clip.bounds
        guard end > prior.height, end <= prior.maxY + 0.5, end > current.maxY,
              current.height > 0, current.height < prior.height, current.width == prior.width,
              current.origin == prior.origin else { return }
        // A window can have a bottom content inset. Let the clip constrain
        // the old visible edge instead of assuming it ends at the text frame.
        let desired = current.offsetBy(dx: 0, dy: prior.maxY - current.maxY)
        let targetY = clip.constrainBoundsRect(desired).minY
        guard targetY > current.minY, frame.size == newSize, contentView === clip, documentView === view,
              ownsEndInsertion(view, system), system.editRevision == revision, clip.bounds == current,
              abs(view.frame.maxY - end) <= 0.5 else { return }
        clip.scroll(to: NSPoint(x: current.minX, y: targetY))
        if contentView === clip, documentView === view {
            reflectScrolledClipView(clip)
        }
    }

    private func ownsEndInsertion(_ view: EditorTextView, _ system: EditorTextSystem) -> Bool {
        guard window?.firstResponder === view, view.owningSystem === system,
              system.scrollView === self, !system.isDetachedFromEditorView,
              !system.isRestoringReadingPosition, system.sourceReveal == nil, system.pendingCaretJump == nil,
              !view.hasMarkedText(), view.selectedRanges.count == 1,
              let length = view.textStorage?.length, length > 0 else { return false }
        return view.selectedRange() == NSRange(location: length, length: 0)
    }
}
