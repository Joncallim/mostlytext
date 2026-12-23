import AppKit

public extension EditorTextSystem {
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

    internal func canSettleReadingPosition() -> Bool {
        guard isRestoringReadingPosition else { return true }
        guard textView.window != nil, let scrollView, !scrollView.contentView.bounds.isEmpty else { return false }
        guard let snapshot = pendingExternalViewport, !textView.hasMarkedText(),
              snapshot.selectedRange == selectedRange, pendingExternalViewportRevision == editRevision else {
            cancelPendingExternalViewport()
            return false
        }
        return true
    }

    internal func finishReadingPosition(_ request: UUID?) {
        guard let request, readingRequest == request else { return }
        readingRequest = nil
        // A clamped correction can leave the current origin unchanged.
        // Preview must still get a chance to align with the settled editor.
        (textView.delegate as? EditorView.Coordinator)?.editorAttachmentDidChange()
    }
}
