import AppKit

/// Only the original session can supply a column. Preview navigation and
/// a replacement from disk carry the reader's vertical location alone.
/// A remount gets a fresh identity even for an identical selection.
struct EditorReadingRequest: Equatable, Sendable {
    private let id = UUID()
    let column: NSRange?
    let restoresViewport: Bool
    let savedPixels: EditorViewportSnapshot?

    init(column: NSRange? = nil, restoresViewport: Bool = true, savedPixels: EditorViewportSnapshot? = nil) {
        self.column = column
        self.restoresViewport = restoresViewport
        self.savedPixels = savedPixels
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
        readingRequest = EditorReadingRequest(
            column: column ? selection : nil, restoresViewport: !pixelsOnly || snapshot.scrollOffset > 0,
            savedPixels: pixelsOnly && snapshot.scrollOffset > 0 ? snapshot : nil
        )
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
        guard let request = readingRequest else { return true }
        guard let window = textView.window, let scrollView, !scrollView.contentView.bounds.isEmpty else {
            if readingRequest == request {
                waitingForReadingBounds = true
            }
            return false
        }
        guard readingRequest == request else { return false }
        waitingForReadingBounds = false
        // A changed font or wrap width can leave the view's layout behind
        // TextKit's new fragment estimates. Resolve that layout before
        // measuring the saved paragraph, while scroll reports are held.
        if pendingReadingPosition?.topVisibleUTF16Offset != nil {
            textView.layoutSubtreeIfNeeded()
        }
        guard !Task.isCancelled, readingRequest == request else { return false }
        guard self.scrollView === scrollView, textView.window === window, pendingReadingPosition != nil else {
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

    internal func finishReadingPosition(
        _ request: EditorReadingRequest?, anchor: EditorViewportSnapshot? = nil, correcting: Bool = false
    ) {
        guard let request, readingRequest == request else { return }
        if request.restoresViewport {
            layoutReadingViewport(for: request, anchor: anchor)
            guard readingRequest == request else { return }
        }
        if let selection = request.column {
            revealSavedColumn(selection, request: request)
        }
        if let position = anchor ?? request.savedPixels,
           let clip = scrollView?.contentView, let window = textView.window,
           position.topVisibleUTF16Offset == nil || position.topVisibleUTF16Offset == topVisibleUTF16Offset {
            let paragraph = RestoredViewport(snapshot: position, clip: clip, window: window, revision: editRevision)
            guard readingRequest == request else { return }
            restoredViewport = paragraph
        }
        guard readingRequest == request else { return }
        readingRequest = nil
        (textView.delegate as? EditorView.Coordinator)?.reportSettledReadingPosition(in: self)
        // The consumer can measure other paragraphs without another
        // text view layout. Check once after the initial handoff.
        if !correcting {
            checkRestoredParagraph()
        }
    }

    /// Resolve TextKit's visible paragraphs while this request still
    /// owns the report. A layout callback can itself deliver navigation.
    private func layoutReadingViewport(for request: EditorReadingRequest, anchor: EditorViewportSnapshot?) {
        guard let scroll = scrollView, let window = textView.window else { return }
        let revision = editRevision
        let selection = selectedRange
        // One correction for changed estimates, one if that scroll itself
        // invalidated layout. The last pass measures the actual result,
        // including a paragraph which cannot scroll past the page limit.
        for pass in 0 ... 2 {
            let placement = anchor.map {
                RestoredViewport(snapshot: $0, clip: scroll.contentView, window: window, revision: revision)
            }
            guard readingRequest == request else { return }
            // Let the frame setter recognise a native clamp even before
            // the first report. No delayed check runs during the request.
            restoredViewport = placement
            layoutManager.textViewportLayoutController.layoutViewport()
            guard pass < 2, let placement, readingRequest == request,
                  placement.snapshot.topVisibleUTF16Offset != topVisibleUTF16Offset,
                  resolveDisplacedParagraph(placement, for: request) else { break }
        }
        guard readingRequest == request else { return }
        restoredViewport = nil
        if scrollView !== scroll || textView.window !== window || editRevision != revision ||
            selectedRange != selection || textView.hasMarkedText() {
            cancelPendingExternalViewport()
        }
    }

    /// Restyling can invalidate the view and then replace the paragraph
    /// estimates as the viewport lays out. Settle both before measuring
    /// the target again.
    private func resolveDisplacedParagraph(_ placement: RestoredViewport, for request: EditorReadingRequest) -> Bool {
        guard placement.stillVisible(in: self), readingRequest == request else { return false }
        textView.layoutSubtreeIfNeeded()
        guard placement.stillVisible(in: self), readingRequest == request else { return false }
        layoutManager.textViewportLayoutController.layoutViewport()
        return reapply(placement, for: request)
    }

    private func reapply(_ paragraph: RestoredViewport, for request: EditorReadingRequest) -> Bool {
        guard paragraph.stillVisible(in: self), readingRequest == request else { return false }
        pendingExternalViewport = paragraph.snapshot
        pendingExternalViewportRevision = paragraph.revision
        let placed = applyPendingExternalViewport(resolveLimit: true) { paragraph.stillVisible(in: self) }
        guard readingRequest == request else { return false }
        pendingExternalViewport = nil
        pendingExternalViewportRevision = nil
        return placed
    }

    /// Run outside AppKit's layout callback. Multiple layouts can share
    /// this one observation. A newer reading request invalidates it.
    internal func checkRestoredParagraph() {
        guard readingRequest == nil, let paragraph = restoredViewport, paragraph.check == nil else { return }
        paragraph.check = Task { @MainActor [weak self, weak paragraph] in
            guard let self, let paragraph, restoredViewport === paragraph else { return }
            defer { paragraph.check = nil }
            let attached = paragraph.stillVisible(in: self)
            let top = attached ? topVisibleUTF16Offset : nil
            let unchanged = attached && paragraph.stillVisible(in: self)
            guard restoredViewport === paragraph else { return }
            guard let top, unchanged, readingRequest == nil,
                  pendingExternalViewport == nil, pendingScrollOffset == nil else {
                restoredViewport = nil
                return
            }
            guard let target = paragraph.snapshot.topVisibleUTF16Offset else {
                paragraph.reportIfChanged(top, in: self)
                return
            }
            guard top != target else { return }

            // Consume before scrolling. The move can synchronously lay out
            // the editor again. Only a successful placement can watch for
            // a later layout, at the new origin and without a frame pass.
            restoredViewport = nil
            let request = EditorReadingRequest()
            readingRequest = request
            let placed = reapply(paragraph, for: request)
            finishReadingPosition(request, anchor: placed ? paragraph.snapshot : nil, correcting: true)
        }
    }

    /// The clip can report its own height inside the measurement setter.
    /// If even the two insets no longer fit, that would discard the text
    /// height and clamp a valid offset. Protect only the current measurement
    /// for this request. The view caps the floor at its existing height.
    internal func savedColumnFloor(for proposed: NSSize) -> CGFloat {
        guard readingRequest?.column != nil, !isDetachedFromEditorView,
              textView.isHorizontallyResizable,
              proposed.height < 2 * textView.textContainerInset.height,
              let signature = lastFrameSyncSignature, signature.editRevision == editRevision,
              signature.width == proposed.width else { return 0 }
        return measuredContentHeight
    }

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
    private func revealSavedColumn(_ selection: NSRange, request: EditorReadingRequest) {
        guard selection.length == 0, selection.location > 0,
              textView.isHorizontallyResizable, let scroll = scrollView,
              let window = textView.window else { return }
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
                editRevision == revision && readingRequest == request
        }
        guard ownsRequest(), let visible = paragraphsForColumn(in: clip, bounds: bounds),
              visible.location <= selection.location, selection.location <= NSMaxRange(visible),
              ownsRequest(), let caret = insertionRect(selection, in: scroll),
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
                guard ownsRequest(settled), insertionRect(selection, in: scroll) == caret else { return }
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

/// Geometry measured before a saved column is revealed. A change inside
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
