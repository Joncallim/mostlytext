import AppKit

/// The paint task owns this request for one redraw. Don't retain a window,
/// its first responder, or the clip view while layout catches up.
@MainActor
package final class EditorRedrawAnchor {
    fileprivate weak var scroll: NSScrollView?
    fileprivate weak var clip: NSClipView?
    fileprivate weak var window: NSWindow?
    fileprivate var bounds: CGRect = .zero
    fileprivate var scrollerFloor: CGFloat = 0
    fileprivate let insertion: NSRange
    fileprivate let revision: UInt64

    fileprivate init(scroll: NSScrollView, window: NSWindow, insertion: NSRange, revision: UInt64) {
        self.scroll = scroll
        self.window = window
        self.insertion = insertion
        self.revision = revision
    }

    /// A partially clipped caret still belongs to the visible row. Its
    /// segment may have zero width, so rectangle intersection is insufficient.
    fileprivate func shows(_ caret: CGRect) -> Bool {
        !bounds.isEmpty && caret.height > 0 && caret.minX >= bounds.minX && caret.minX < bounds.maxX &&
            caret.maxY > bounds.minY && caret.minY < bounds.maxY && caret.minY.isFinite && caret.maxY.isFinite
    }
}

extension EditorTextSystem {
    /// AppKit can announce the same selection twice during a redraw.
    /// Do not read layout here. A real departure must still cancel the
    /// request even if the caret immediately returns to its old location.
    func cancelRedrawForChangedSelection() {
        guard let anchor = redrawAnchor else { return }
        if textView.selectedRanges.count != 1 || selectedRange != anchor.insertion || textView.hasMarkedText() {
            redrawAnchor = nil
        }
    }

    /// A height change retires the old clip. Transfer a still-current
    /// insertion to the resize correction before AppKit changes the bounds.
    /// A later paint can still supersede that correction during layout.
    func transferRedrawToResize() -> Bool {
        guard let anchor = redrawAnchor else { return true }
        guard ownsRedraw(anchor) else { return false }
        redrawAnchor = nil
        return true
    }

    /// Called from inside TextKit's frame setter. Use the captured clip
    /// directly. Asking the scroll view to lay out here can reenter sizing.
    var redrawScrollerFloor: CGFloat {
        guard let anchor = redrawAnchor, anchor.scrollerFloor > 0,
              anchor.revision == editRevision, anchor.clip?.bounds == anchor.bounds,
              anchor.window?.firstResponder === textView, !isDetachedFromEditorView,
              !isPerformingProgrammaticTextUpdate, !isApplyingMultiRangeTransaction
        else { return 0 }
        return anchor.scrollerFloor
    }

    /// TextKit may report less height between the plain and coloured
    /// redraws than the current insertion actually needs. Shrinking the
    /// document frame would move the clip itself before colour returns.
    var activeRedrawHeight: CGFloat {
        guard let anchor = redrawAnchor, ownsRedraw(anchor) else { return 0 }
        return min(textView.frame.height, anchor.bounds.maxY)
    }
}

package extension EditorTextSystem {
    /// TextKit can widen a one-character edit to its paragraph. An insertion
    /// may also be at the end of storage. Require the *actual* caret to be
    /// visible, since a single wrapped paragraph can span several screens.
    func visibleInsertion(after edit: NSRange, in painted: NSRange) -> EditorRedrawAnchor? {
        let insertion = selectedRange
        // Even a measured document can lose its final visual line during
        // an attribute redraw. Protect only an insertion in the painted
        // edit. Do not seek to an offscreen end or keep an empty frame.
        guard let length = textView.textStorage?.length, length > 0,
              length > ContentHeightMeter.estimationThreshold || insertion.location == length,
              insertion.length == 0, insertion.location >= edit.location, insertion.location <= NSMaxRange(edit),
              NSLocationInRange(insertion.location, painted) ||
              (insertion.location == length && NSMaxRange(painted) == length),
              let scrollView, let window = textView.window
        else { return nil }
        let anchor = EditorRedrawAnchor(
            scroll: scrollView,
            window: window,
            insertion: insertion,
            revision: editRevision
        )
        // Reading contentView can itself reenter navigation. Install first.
        redrawAnchor = anchor
        let clip = scrollView.contentView
        anchor.clip = clip
        anchor.bounds = clip.bounds
        let reservesWidth = scrollView.scrollerStyle == .legacy && scrollView.autohidesScrollers &&
            scrollView.hasVerticalScroller
        guard ownsRedraw(anchor), let caret = insertionRect(insertion, in: scrollView),
              anchor.shows(caret),
              ownsRedraw(anchor)
        else { return nil }
        // A legacy scrollbar occupies layout width. If a transient estimate
        // fits exactly, hiding it rewraps the document before we can recover
        // the edited line. Keep a point of scrollable content for this edit.
        if reservesWidth {
            anchor.scrollerFloor = max(anchor.bounds.maxY, anchor.bounds.height + 1)
        }
        return anchor
    }

    /// Correct only a line displaced under an unchanged clip. Never turn this
    /// into a new navigation command or follow an already offscreen caret.
    func restoreDisplacedInsertion(_ anchor: EditorRedrawAnchor, whileCurrent current: () -> Bool) {
        guard let clip = anchor.clip, let scroll = anchor.scroll, ownsRedraw(anchor),
              let initial = insertionRect(anchor.insertion, in: scroll), !anchor.shows(initial),
              current(), ownsRedraw(anchor)
        else { return }
        // During attribute delivery the document frame itself can briefly
        // shrink to the original clip. Resolve it before constraining a scroll.
        syncFrameHeightToContent()
        guard current(), ownsRedraw(anchor),
              let caret = insertionRect(anchor.insertion, in: scroll), !anchor.shows(caret),
              let origin = EditorCaretJump.correction(for: caret, in: anchor.bounds)
        else { return }
        let constrained = clip.constrainBoundsRect(CGRect(origin: origin, size: anchor.bounds.size))
        guard current(), ownsRedraw(anchor) else { return }
        redrawAnchor = nil
        clip.scroll(to: constrained.origin)
        if scroll.contentView === clip, scroll.documentView === textView {
            scroll.reflectScrolledClipView(clip)
        }
    }

    private func ownsRedraw(_ anchor: EditorRedrawAnchor) -> Bool {
        guard let window = anchor.window, let scroll = anchor.scroll,
              scroll.contentView === anchor.clip, scroll.documentView === textView,
              scroll.contentView.bounds == anchor.bounds, scrollView === scroll,
              window === textView.window, window.firstResponder === textView,
              !textView.hasMarkedText(), textView.selectedRanges.count == 1,
              selectedRange == anchor.insertion, !isDetachedFromEditorView,
              !isPerformingProgrammaticTextUpdate, !isApplyingMultiRangeTransaction,
              pendingExternalViewport == nil, pendingCaretJump == nil, sourceReveal == nil,
              editRevision == anchor.revision, redrawAnchor === anchor
        else { return false }
        return true
    }
}
