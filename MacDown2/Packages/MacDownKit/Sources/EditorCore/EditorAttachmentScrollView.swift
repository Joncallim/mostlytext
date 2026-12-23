import AppKit

final class EditorAttachmentScrollView: NSScrollView {
    var onWindowChange: (() -> Void)?

    /// If a temporary expansion clamped a reader near the bottom, the
    /// matching contraction should restore their top, not reveal the caret.
    private struct ClampedReader {
        let top: CGFloat
        let expanded: NSRect
        let revision: UInt64
    }

    private var reader: ClampedReader?
    private var resizeGeneration: UInt64 = 0

    func cancelResizeCorrection() {
        resizeGeneration &+= 1
        reader = nil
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
    /// leaves it there on contraction, clipping a focused last insertion.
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

        // Tiling and constraining the clip can synchronously navigate, even
        // to the same coordinates, or replace the document entirely.
        func isCurrent() -> Bool {
            frame.size == newSize && contentView === clip && documentView === view &&
                ownsEndInsertion(view, system) && system.editRevision == revision &&
                generation == resizeGeneration
        }

        let current = clip.bounds
        guard current.height > 0, current.width == prior.width, isCurrent() else { return }
        let held = previous.flatMap { anchor in
            anchor.revision == revision && anchor.expanded == prior ? anchor.top : nil
        }
        if current.height > prior.height, current.minY < prior.minY, held != nil || end > prior.maxY + 0.5 {
            reader = ClampedReader(top: held ?? prior.minY, expanded: current, revision: revision)
            return
        }
        guard current.height < prior.height, current.origin == prior.origin,
              let desired = held ?? endOffset(in: system, prior: prior, height: current.height, end: end),
              desired > current.minY else { return }
        let bounds = current.offsetBy(dx: 0, dy: desired - current.minY)
        let targetY = clip.constrainBoundsRect(bounds).minY
        guard targetY > current.minY, clip.bounds == current, isCurrent() else { return }
        clip.scroll(to: NSPoint(x: current.minX, y: targetY))
        guard contentView === clip, documentView === view else { return }
        reflectScrolledClipView(clip)
        // AppKit may restore the height in several smaller steps.
        if let held, targetY + 0.5 < held, isCurrent() {
            reader = ClampedReader(top: held, expanded: clip.bounds, revision: revision)
        }
    }

    private func endOffset(
        in system: EditorTextSystem, prior: NSRect, height: CGFloat, end: CGFloat
    ) -> CGFloat? {
        if prior.minY <= 0 {
            // A page that fitted before tiling has a frame padded to the
            // viewport. Follow its measured text, never that padding.
            guard let signature = system.lastFrameSyncSignature, signature.editRevision == system.editRevision,
                  signature.width == system.textView.frame.width, system.measuredContentHeight <= prior.maxY + 0.5
            else { return nil }
            return min(end, system.measuredContentHeight) - height
        }
        // The clip can extend beyond the frame by the bottom content inset.
        return end <= prior.maxY + 0.5 ? prior.maxY - height : nil
    }

    private func ownsEndInsertion(_ view: EditorTextView, _ system: EditorTextSystem) -> Bool {
        guard window?.firstResponder === view, view.owningSystem === system, system.scrollView === self,
              system.canApplyCommandEdit, !system.isApplyingMultiRangeTransaction,
              !system.isRestoringReadingPosition, system.pendingExternalViewport == nil,
              system.pendingScrollOffset == nil, system.sourceReveal == nil, system.pendingCaretJump == nil,
              system.redrawAnchor == nil, view.selectedRanges.count == 1,
              let length = view.textStorage?.length, length > 0 else { return false }
        return view.selectedRange() == NSRange(location: length, length: 0)
    }
}
