import AppKit

/// Only the original session can supply a column. Preview navigation and
/// a replacement from disk carry the reader's vertical location alone.
/// A remount gets a fresh identity even for an identical selection.
struct EditorReadingRequest: Equatable {
    private let id = UUID()
    let column: NSRange?

    init(column: NSRange? = nil) {
        self.column = column
    }
}

public extension EditorTextSystem {
    /// An IME can place a provisional caret beyond the end of the model.
    /// The session stores the primary selection from before that input.
    var committedSelectionForSession: NSRange? {
        if textView.hasMarkedText() {
            return (textView as? EditorTextView)?.selectionBeforeMark
        }
        return selectionSet.primaryRange
    }

    /// The same revision and selection own the saved fragment until the
    /// attached editor has measured it or the reader takes over.
    var isRestoringReadingPosition: Bool {
        readingRequest != nil
    }

    /// A session write, pane change or disk reload can arrive before
    /// the first usable frame. Keep the request only while it is current.
    internal var pendingReadingPosition: EditorViewportSnapshot? {
        guard readingRequest != nil, let pendingExternalViewport,
              pendingExternalViewportRevision == editRevision,
              pendingExternalViewport.selectedRange == selectedRange,
              !textView.hasMarkedText() else { return nil }
        return pendingExternalViewport
    }

    func requestedOrVisiblePosition() -> EditorViewportSnapshot {
        pendingReadingPosition ?? viewportSnapshot()
    }

    /// A formatter may have moved a line break without removing the old
    /// offset. The exact end of a shortened document has no fragment.
    internal func hasReadingAnchor(_ snapshot: EditorViewportSnapshot) -> Bool {
        guard let location = snapshot.topVisibleUTF16Offset, location >= 0,
              !lineIndexNeedsRebuild, location < lineIndex.utf16Length,
              let inset = snapshot.topVisibleFragmentOffset, inset.isFinite else { return false }
        let line = lineIndex.line(atUTF16Offset: location)
        return lineIndex.lineStartOffsets[line - 1] == location
    }

    /// The caller has validated the document lifetime and source. A
    /// fragment may only start at a real line boundary in this revision.
    func restoreReadingPosition(_ snapshot: EditorViewportSnapshot) {
        guard snapshot.scrollOffset > 0 || (snapshot.topVisibleUTF16Offset == nil &&
            snapshot.topVisibleFragmentOffset == nil) else { return }
        resumeReadingPosition(snapshot, restoreColumn: true)
    }

    /// A pane can disappear before its first measured frame. An accepted
    /// source paragraph is still usable with a zero pixel fallback.
    internal func resumeReadingPosition(_ snapshot: EditorViewportSnapshot, restoreColumn: Bool) {
        guard !textView.hasMarkedText(), snapshot.selectedRange == selectedRange,
              snapshot.scrollOffset >= 0, snapshot.scrollOffset.isFinite else { return }
        let pixelsOnly = snapshot.topVisibleUTF16Offset == nil && snapshot.topVisibleFragmentOffset == nil
        // An inactive tab starts with default wrapping. Remember its saved
        // column even at y = 0 and check the real setting after attachment.
        let selection = snapshot.selectedRange
        let column = restoreColumn && selection.length == 0 && selection.location > 0 &&
            (isDetachedFromEditorView || textView.isHorizontallyResizable)
        guard pixelsOnly ? (snapshot.scrollOffset > 0 || column) : hasReadingAnchor(snapshot) else { return }
        cancelPendingExternalViewport()
        readingRequest = EditorReadingRequest(column: column ? selection : nil)
        pendingExternalViewport = snapshot
        pendingExternalViewportRevision = editRevision
        pendingScrollOffset = snapshot.scrollOffset
        if scrollView != nil, textView.window != nil {
            scheduleFrameHeightSync()
        }
    }

    /// At mount the editor may be just 50,000 points tall. A legacy
    /// session (or a reload with no surviving paragraph) must be bounded
    /// by the actual document at its final width instead of this estimate.
    internal func deferPixelPositionUntilAttached() -> Bool {
        guard let offset = pendingScrollOffset, offset.isFinite, offset > 0,
              pendingExternalViewport?.topVisibleUTF16Offset == nil,
              !textView.hasMarkedText() else { return false }
        if let pendingExternalViewport {
            guard pendingExternalViewportRevision == editRevision,
                  clampedToLiveText(pendingExternalViewport.selectedRange) == selectedRange else { return false }
        }
        let fallback = EditorViewportSnapshot(selectedRange: selectedRange, scrollOffset: offset)
        resumeReadingPosition(fallback, restoreColumn: false)
        return isRestoringReadingPosition
    }

    /// Consume this offset before scrolling. Reading the clip or applying
    /// the origin can itself deliver navigation or replace this mount.
    internal func applyPendingScrollOffset() {
        guard let scrollView, let offset = pendingScrollOffset else { return }
        let request = readingRequest
        let clip = scrollView.contentView
        var origin = clip.bounds.origin
        guard scrollView.contentView === clip, self.scrollView === scrollView,
              request == readingRequest, pendingScrollOffset == offset else { return }
        origin.y = offset
        pendingScrollOffset = nil
        clip.scroll(to: origin)
        if self.scrollView === scrollView, clip.enclosingScrollView === scrollView {
            scrollView.reflectScrolledClipView(clip)
        }
    }

    internal func canSettleReadingPosition() -> Bool {
        guard isRestoringReadingPosition else { return true }
        guard textView.window != nil, let scrollView, !scrollView.contentView.bounds.isEmpty else {
            waitingForReadingBounds = isRestoringReadingPosition
            return false
        }
        waitingForReadingBounds = false
        guard isRestoringReadingPosition else { return false }
        guard let snapshot = pendingExternalViewport, !textView.hasMarkedText(),
              snapshot.selectedRange == selectedRange, pendingExternalViewportRevision == editRevision else {
            cancelPendingExternalViewport()
            return false
        }
        return true
    }

    /// An empty first layout is not a failed restore. Resume only once
    /// when the mounted clip becomes usable, never on a polling timer.
    internal func resumeReadingWithUsableBounds() {
        guard waitingForReadingBounds, let request = readingRequest,
              textView.window != nil, let scrollView, !scrollView.contentView.bounds.isEmpty,
              self.scrollView === scrollView, waitingForReadingBounds, readingRequest == request else { return }
        waitingForReadingBounds = false
        scheduleFrameHeightSync()
    }

    internal func finishReadingPosition(_ request: EditorReadingRequest?) {
        guard let request, readingRequest == request else { return }
        if let selection = request.column {
            revealSavedColumn(selection, request: request)
        }
        guard readingRequest == request else { return }
        readingRequest = nil
        (textView.delegate as? EditorView.Coordinator)?.reportSettledReadingPosition(in: self)
    }

    /// A saved selection may be on a different page from the reader.
    /// Only a visible insertion row can justify moving sideways. The
    /// line numbers cover part of the clip, even when the clip starts at zero.
    private func revealSavedColumn(_ selection: NSRange, request: EditorReadingRequest) {
        guard selection.length == 0, selection.location > 0,
              textView.isHorizontallyResizable, let scroll = scrollView,
              let window = textView.window else { return }
        let revision = editRevision
        let clip = scroll.contentView
        let bounds = clip.bounds
        let insets = clip.contentInsets
        func matchesInsets(_ current: NSEdgeInsets) -> Bool {
            insets.left == current.left && insets.right == current.right &&
                insets.top == current.top && insets.bottom == current.bottom
        }
        func ownsRequest(_ expected: NSRect? = nil) -> Bool {
            scroll.documentView === textView && scroll.contentView === clip &&
                matchesInsets(clip.contentInsets) && (expected == nil || clip.bounds == expected) &&
                textView.window === window && scrollView === scroll && !isDetachedFromEditorView &&
                textView.isHorizontallyResizable && !textView.hasMarkedText() && selectedRange == selection &&
                editRevision == revision && readingRequest == request
        }
        guard ownsRequest(), let visible = visibleUTF16Range,
              visible.location <= selection.location, selection.location <= NSMaxRange(visible),
              ownsRequest(), let caret = insertionRect(selection, in: scroll),
              caret.height > 0, caret.midY >= bounds.minY, caret.midY < bounds.maxY,
              caret.minX.isFinite else { return }
        let left = max(0, insets.left)
        let width = bounds.width - left - max(0, insets.right)
        guard width > 0, caret.minX < bounds.minX + left || caret.minX >= bounds.minX + left + width,
              ownsRequest(bounds) else { return }
        var target = bounds
        target.origin.x = max(-left, caret.minX - left - width / 2)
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
            guard textView.frame.height == frame.height, textView.frame.width > frame.width,
                  preservesReadingRow(from: bounds, to: settled, height: frame.height,
                                      scale: window.backingScaleFactor) else { return }
        }
        guard ownsRequest(settled) else { return }
        let constrained = clip.constrainBoundsRect(target)
        guard ownsRequest(settled) else { return }
        clip.scroll(to: NSPoint(x: constrained.minX, y: bounds.minY))
        if ownsRequest() {
            scroll.reflectScrolledClipView(clip)
        }
    }

    /// When widening a flipped document, AppKit can round-trip a fractional
    /// origin through the opposite edge, sometimes shifting it back one pixel.
    /// Accept only those two results during our resize. Outside that setter,
    /// even a subpixel scroll invalidates the measured position.
    private func preservesReadingRow(from original: NSRect, to resized: NSRect,
                                     height: CGFloat, scale: CGFloat) -> Bool {
        guard original.size == resized.size, original.minX == resized.minX else { return false }
        let edge = height - original.minY
        let shift = (height - resized.minY) - edge
        return shift == 0 || (edge * scale != (edge * scale).rounded() && shift * scale == 1)
    }
}
