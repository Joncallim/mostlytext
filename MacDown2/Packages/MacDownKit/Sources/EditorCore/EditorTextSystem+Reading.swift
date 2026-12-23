import AppKit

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

    /// A second quit can arrive before the window attaches. Do not replace
    /// its requested location with a provisional window's geometry.
    func readingPositionForSession() -> EditorViewportSnapshot {
        if readingRequest != nil, let pendingExternalViewport,
           pendingExternalViewportRevision == editRevision {
            return pendingExternalViewport
        }
        return viewportSnapshot()
    }

    /// The caller has validated the document lifetime and source. A
    /// fragment may only start at a real line boundary in this revision.
    func restoreReadingPosition(_ snapshot: EditorViewportSnapshot) {
        guard let location = snapshot.topVisibleUTF16Offset,
              location >= 0, location < lineIndex.utf16Length,
              !lineIndexNeedsRebuild, !textView.hasMarkedText(),
              snapshot.selectedRange == selectedRange,
              let inset = snapshot.topVisibleFragmentOffset, inset.isFinite,
              snapshot.scrollOffset > 0, snapshot.scrollOffset.isFinite else { return }
        let line = lineIndex.line(atUTF16Offset: location)
        guard lineIndex.lineStartOffsets[line - 1] == location else { return }
        cancelPendingExternalViewport()
        readingRequest = UUID()
        pendingExternalViewport = snapshot
        pendingExternalViewportRevision = editRevision
        pendingScrollOffset = snapshot.scrollOffset
        if textView.window != nil {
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
        pendingExternalViewport = EditorViewportSnapshot(selectedRange: selectedRange, scrollOffset: offset)
        pendingExternalViewportRevision = editRevision
        readingRequest = UUID()
        return true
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

    internal func finishReadingPosition(_ request: UUID?) {
        guard let request, readingRequest == request else { return }
        readingRequest = nil
        (textView.delegate as? EditorView.Coordinator)?.reportSettledReadingPosition(in: self)
    }
}
