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

    private struct InsertionEdge {
        let revision: UInt64
        let size: NSSize
        let bottom: CGFloat
        let bounds: NSRect

        func minimum(for frame: NSSize, in visible: NSRect) -> CGFloat? {
            guard size.width == frame.width else { return nil }
            if bounds == visible {
                return bottom
            }
            // Finishing layout can grow the document and move the clip
            // down with it. Protect only the new end, never a reader
            // who moved up or stopped short of it.
            guard frame.height > size.height, visible.size == bounds.size,
                  visible.minX == bounds.minX, visible.minY > bounds.minY,
                  visible.minY < frame.height, visible.maxY + 0.5 >= frame.height
            else { return nil }
            return frame.height
        }
    }

    private(set) var rowGeneration: UInt64 = 0
    private var revealedRow: RevealedRow? {
        didSet { rowGeneration &+= 1 }
    }

    private var insertionEdge: InsertionEdge?
    private var insertionGeneration: UInt64 = 0
    private var reader: ClampedReader?
    private var resizePrimary: NSRange?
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

    /// After native Paste or Redo the last fragment can briefly become
    /// unavailable while its style settles. Only protect a previously
    /// visible insertion. Never move the reader or grow the document.
    func keepVisibleEnd(_ insertion: NSRange, in bounds: NSRect, bottom: CGFloat, owner: EditorTextSystem) {
        let size = owner.textView.frame.size
        resizePrimary = insertion
        insertionGeneration &+= 1
        insertionEdge = InsertionEdge(
            revision: owner.contentRevision, size: size, bottom: min(bottom, bounds.maxY, size.height),
            bounds: bounds
        )
    }

    /// The frame setter must not ask TextKit for new layout.
    func minimumVisibleEnd(for view: EditorTextView, owner: EditorTextSystem) -> CGFloat {
        guard let edge = insertionEdge, edge.revision == owner.contentRevision,
              let visible = view.superview?.bounds,
              view.window?.firstResponder === view, owner.scrollView === self,
              !owner.isDetachedFromEditorView, !owner.isPerformingProgrammaticTextUpdate,
              !owner.isApplyingMultiRangeTransaction, !view.hasMarkedText(),
              resizePrimary == view.selectedRange(), view.selectedRanges.count == 1
        else { return 0 }
        return edge.minimum(for: view.frame.size, in: visible) ?? 0
    }

    /// Retire only the pending Paste or history insertion. After a
    /// temporary expansion, the final row can move again as TextKit
    /// finishes measuring the document. Never follow a reader away.
    func finishInsertionLayout() {
        guard insertionEdge != nil else { return }
        let generation = insertionGeneration
        defer {
            // A native bounds read can replace the current height pass.
            // Its successor must still see an otherwise valid request.
            if !Task.isCancelled, generation == insertionGeneration {
                insertionEdge = nil
            }
        }
        guard let view = documentView as? EditorTextView, let system = view.owningSystem,
              let insertion = resizePrimary else { return }
        let clip = contentView
        let visible = clip.bounds
        func isCurrent() -> Bool {
            contentView === clip && documentView === view && ownsActiveEnd(view, system) &&
                minimumVisibleEnd(for: view, owner: system) > 0 && clip.bounds == visible &&
                generation == insertionGeneration && insertionEdge != nil && !Task.isCancelled
        }
        guard isCurrent(), let caret = system.insertionRect(insertion, in: self),
              caret.height > 0, caret.height <= visible.height, caret.maxY > visible.maxY,
              isCurrent() else { return }
        let desired = min(caret.minY, ceil(caret.maxY - visible.height))
        _ = correctHeight(desired, in: visible, clip: clip, view: view, current: isCurrent)
    }

    func cancelResizeCorrection() {
        revealedRow = nil
        insertionEdge = nil
        resizeGeneration &+= 1
        reader = nil
        resizePrimary = nil
    }

    func selectionDidChange(in view: NSTextView) {
        // AppKit can repeat an unchanged selection while the clip tiles.
        // Explicit navigation already cancels even at the same coordinates.
        if resizePrimary == nil || resizePrimary != activePrimary(view) {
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
        prepareForWidthChange(from: oldSize, to: newSize)
        let previous = reader
        let insertion = insertionEdge
        cancelResizeCorrection()
        let generation = resizeGeneration
        guard newSize.width == oldSize.width, newSize.height > 0, oldSize.height > 0,
              let view = documentView as? EditorTextView, let system = view.owningSystem,
              ownsActiveEnd(view, system), let primary = activePrimary(view),
              isOnFinalRow(primary, in: system), resizeGeneration == generation,
              system.transferRedrawToResize(), resizeGeneration == generation
        else {
            super.setFrameSize(newSize)
            return
        }
        resizePrimary = primary
        let revision = system.editRevision
        let clip = contentView
        let prior = clip.bounds
        let edge = insertion.flatMap {
            $0.revision == revision ? $0.minimum(for: view.frame.size, in: prior) : nil
        }
        let end = view.frame.maxY
        // Tiling and constraining the clip can synchronously navigate, even
        // to the same coordinates, or replace the document entirely.
        super.setFrameSize(newSize)

        func isCurrent() -> Bool {
            frame.size == newSize && contentView === clip && documentView === view &&
                ownsActiveEnd(view, system) && system.redrawAnchor == nil && system.editRevision == revision &&
                activePrimary(view) == primary && generation == resizeGeneration
        }

        let change = HeightChange(prior: prior, end: end, edge: edge, previous: previous)
        finishHeightChange(change, in: clip, view: view, owner: system, isCurrent: isCurrent)
    }

    private struct HeightChange {
        let prior: NSRect
        let end: CGFloat
        let edge: CGFloat?
        let previous: ClampedReader?
    }

    private func finishHeightChange(
        _ change: HeightChange, in clip: NSClipView, view: EditorTextView, owner system: EditorTextSystem,
        isCurrent: () -> Bool
    ) {
        let revision = system.editRevision
        guard let primary = resizePrimary else { return }
        let prior = change.prior, current = clip.bounds
        let end = change.edge ?? change.end
        guard current.height > 0, current.width == prior.width, isCurrent() else { return }
        let held = readerTop(change.previous, revision: revision, prior: prior, current: current, end: end)
        // AppKit can pass through a page that fits, or through the exact
        // scroll limit, before reaching the final height. Keep the reader's
        // top while it is indistinguishable from that limit.
        defer {
            let visible = clip.bounds
            if let held, visible.maxY + 0.5 >= view.frame.maxY, isCurrent() {
                reader = ClampedReader(top: held, viewport: visible, revision: revision)
            }
        }
        let destination: CGFloat? = if current.height < prior.height, samePosition(prior, current),
                                       let desired = held ?? endOffset(
                                           prior: prior,
                                           current: current,
                                           end: end,
                                           view: view
                                       ),
                                       desired > current.minY {
            correctHeight(desired, in: current, clip: clip, view: view, current: isCurrent)
        } else {
            current.height > prior.height && current.minY <= prior.minY ? current.minY : nil
        }
        guard let edge = change.edge, held == nil, let destination, isCurrent() else { return }
        let settled = clip.bounds
        guard abs(settled.minY - destination) <= 0.5, settled.minX == prior.minX,
              settled.size == current.size, settled.maxY + 0.5 >= edge, settled.minY < edge,
              isCurrent() else { return }
        keepVisibleEnd(primary, in: settled, bottom: edge, owner: system)
    }

    private func correctHeight(
        _ desired: CGFloat, in current: NSRect, clip: NSClipView, view: EditorTextView, current isCurrent: () -> Bool
    ) -> CGFloat? {
        let bounds = current.offsetBy(dx: 0, dy: desired - current.minY)
        let targetY = clip.constrainBoundsRect(bounds).minY
        guard targetY > current.minY, clip.bounds == current, isCurrent() else { return nil }
        clip.scroll(to: NSPoint(x: current.minX, y: targetY))
        if contentView === clip, documentView === view {
            reflectScrolledClipView(clip)
        }
        return targetY
    }

    private func readerTop(
        _ previous: ClampedReader?, revision: UInt64, prior: NSRect, current: NSRect, end: CGFloat
    ) -> CGFloat? {
        if let previous, previous.revision == revision, previous.viewport.size == prior.size,
           samePosition(previous.viewport, prior) {
            return previous.top
        }
        guard current.height > prior.height, end > prior.maxY + 0.5 else { return nil }
        return max(0, prior.minY)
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
        window?.firstResponder === view && view.owningSystem === system && system.scrollView === self &&
            system.canApplyCommandEdit && !system.isApplyingMultiRangeTransaction &&
            !system.isRestoringReadingPosition && system.pendingExternalViewport == nil &&
            system.pendingScrollOffset == nil && system.sourceReveal == nil && system.pendingCaretJump == nil
    }

    private func activePrimary(_ view: NSTextView) -> NSRange? {
        guard let length = view.textStorage?.length, length > 0 else { return nil }
        if view.selectedRanges.count == 1 {
            return view.selectedRange()
        }
        // Undo can restore several words with the last one as primary.
        // AppKit reports the first native range. Use the editor's primary
        // only while the live selection still represents those matches.
        guard let system = (view as? EditorTextView)?.owningSystem,
              let saved = system.storedSelectionSet, saved.isMultiple,
              system.selectionSet == saved else { return nil }
        return saved.primaryRange
    }

    /// A match with trailing text can occupy exactly the same visual row
    /// as the final insertion. Never lay out a distant paragraph here.
    private func isOnFinalRow(_ primary: NSRange, in system: EditorTextSystem) -> Bool {
        guard let length = system.textView.textStorage?.length, length > 0,
              primary.location >= 0, primary.location <= length,
              primary.length >= 0, primary.length <= length - primary.location else { return false }
        if primary.location == length {
            return true
        }
        // A restored phrase may begin on the preceding line. Its exclusive
        // upper bound can also point one line past the selected characters.
        let edge = primary.length == 0 ? primary.location : primary.upperBound - 1
        let storage = system.contentStorage
        let layout = system.layoutManager
        guard let visible = layout.textViewportLayoutController.viewportRange,
              visible.endLocation.compare(storage.documentRange.endLocation) == .orderedSame,
              let location = storage.location(visible.endLocation, offsetBy: -1),
              let fragment = layout.textLayoutFragment(for: location), fragment.state == .layoutAvailable,
              let row = fragment.textLineFragments.last?.characterRange else { return false }
        let start = storage.offset(from: storage.documentRange.location, to: fragment.rangeInElement.location)
        return start >= 0 && start <= edge && row.upperBound == length - start &&
            NSLocationInRange(edge - start, row)
    }
}

extension EditorAttachmentScrollView {
    /// A direct jump has no Paste/Redo layout to finish. Store just the
    /// measured row. A style pass may shorten the frame through it even
    /// after the height meter has finished, before the next keystroke.
    private struct RevealedRow {
        let revision: UInt64
        let owner: ObjectIdentifier
        let clip: ObjectIdentifier
        let bounds: NSRect
        let width: CGFloat
        let top: CGFloat
        let bottom: CGFloat
    }

    var activeRowGeneration: UInt64? {
        revealedRow == nil ? nil : rowGeneration
    }

    struct RevealContext {
        let clip: NSClipView
        let generation: UInt64?
    }

    func keepRevealedEnd(
        _ insertion: NSRange, rect: NSRect, in bounds: NSRect, owner: EditorTextSystem, context: RevealContext
    ) {
        let view = owner.textView
        let size = view.frame.size
        guard window?.firstResponder === view, view.selectedRanges.count == 1,
              owner.canApplyCommandEdit, !owner.isApplyingMultiRangeTransaction,
              context.generation == rowGeneration else { return }
        resizePrimary = insertion
        revealedRow = RevealedRow(
            revision: owner.contentRevision, owner: ObjectIdentifier(owner), clip: ObjectIdentifier(context.clip),
            bounds: bounds, width: size.width, top: rect.minY,
            bottom: min(ceil(rect.maxY), bounds.maxY, size.height)
        )
    }

    fileprivate func forgetRevealedEnd() {
        revealedRow = nil
    }

    func minimumRevealedEnd(for view: EditorTextView, owner: EditorTextSystem, height: CGFloat) -> CGFloat {
        guard let row = revealedRow else { return 0 }
        let generation = rowGeneration
        guard row.revision == owner.contentRevision, row.owner == ObjectIdentifier(owner),
              let clip = view.superview, row.clip == ObjectIdentifier(clip), clip.bounds == row.bounds,
              view.frame.width == row.width, height >= row.top, !view.isHorizontallyResizable,
              view.window?.firstResponder === view, owner.scrollView === self,
              owner.canApplyCommandEdit, !owner.isApplyingMultiRangeTransaction,
              resizePrimary == view.selectedRange(), view.selectedRanges.count == 1
        else {
            if generation == rowGeneration {
                revealedRow = nil
            }
            return 0
        }
        // Reading clip bounds can synchronously install a new presentation.
        return generation == rowGeneration && row.revision == owner.contentRevision ? row.bottom : 0
    }
}

package extension EditorTextSystem {
    /// Presentation changes can replace the line metrics at the same edit revision.
    func invalidateRevealedEnd() {
        (scrollView as? EditorAttachmentScrollView)?.forgetRevealedEnd()
    }
}
