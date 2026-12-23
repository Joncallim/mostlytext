import AppKit

/// The animation's original y coordinate can be wrong once TextKit lays out
/// the destination. Keep the source position valid for this explicit jump
/// only, even when a later jump selects the very same character.
final class EditorCaretJump {
    let range: NSRange
    let revision: UInt64

    init(range: NSRange, revision: UInt64) {
        self.range = range
        self.revision = revision
    }

    /// An insertion point can have zero width, so rectangle intersection
    /// alone cannot tell us whether it is on screen. Leave a little context
    /// above a recovered line and let the clip view constrain the result.
    static func correction(for caret: CGRect, in visible: CGRect) -> CGPoint? {
        guard !visible.isEmpty, caret.height > 0, caret.minX.isFinite, caret.minY.isFinite,
              caret.maxY.isFinite else { return nil }
        var origin = visible.origin
        if caret.minY < visible.minY || caret.maxY > visible.maxY {
            let room = max(0, visible.height - caret.height)
            origin.y = max(0, caret.minY - min(caret.height, room / 2))
        }
        if caret.minX < visible.minX || caret.minX >= visible.maxX {
            origin.x = max(0, caret.minX - visible.width / 2)
        }
        return origin == visible.origin ? nil : origin
    }
}

/// Only lives for one synchronous offscreen reveal. A superseding scroll
/// can cancel this object even when it targets the same text revision.
@MainActor
final class EditorSourceReveal {
    let scroll: NSScrollView
    let revision: UInt64
    weak var observer: EditorView.Coordinator?

    init(scroll: NSScrollView, revision: UInt64) {
        self.scroll = scroll
        self.revision = revision
    }
}

extension EditorTextSystem {
    /// Reserve this reveal before the first viewport read. Resolving
    /// visible fragments can itself call back into the editor.
    func beginSourceReveal(at offset: Int) -> EditorSourceReveal? {
        // Reapplying the frame can synchronously start a newer navigation
        // even when the meter measured the document paragraph by paragraph.
        guard let length = textView.textStorage?.length, length > 0,
              offset <= length, let scrollView,
              !isDetachedFromEditorView, textView.window != nil, !textView.hasMarkedText()
        else { return nil }
        let reveal = EditorSourceReveal(scroll: scrollView, revision: editRevision)
        sourceReveal = reveal
        return reveal
    }

    /// Resolve the destination before measuring a distant scroll. Leave
    /// already visible paragraphs and animated reveals to their normal paths.
    func locateDistantParagraph(at offset: Int, for reveal: EditorSourceReveal) -> Bool {
        // NSScrollView.documentView itself reads the clip view. Check
        // the mount only after installing the cancellable request.
        guard ownsReveal(reveal), let length = textView.textStorage?.length,
              length > ContentHeightMeter.estimationThreshold, offset < length else { return false }
        if let visible = visibleUTF16Range, NSLocationInRange(offset, visible) {
            return false
        }
        guard ownsReveal(reveal),
              let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: offset),
              ownsReveal(reveal) else { return false }
        _ = layoutManager.textViewportLayoutController.relocateViewport(to: location)
        return true
    }

    func ownsReveal(_ reveal: EditorSourceReveal) -> Bool {
        reveal.scroll.documentView === textView && textView.window != nil && !textView.hasMarkedText() &&
            scrollView === reveal.scroll && !isDetachedFromEditorView &&
            editRevision == reveal.revision && sourceReveal === reveal
    }

    func finishSourceReveal(_ reveal: EditorSourceReveal?) {
        guard let reveal, sourceReveal === reveal else { return }
        defer {
            if sourceReveal === reveal {
                sourceReveal = nil
            }
        }
        guard reveal.observer != nil, ownsReveal(reveal) else { return }
        let top = topVisibleUTF16Offset
        guard ownsReveal(reveal), let observer = reveal.observer, observer.system === self else { return }
        sourceReveal = nil
        observer.onScrollChange?(top)
    }

    /// Runs within the explicit animation's existing Preview echo hold.
    /// No selection change, text edit or ordinary frame sync starts this work.
    func settleCaretJump(_ jump: EditorCaretJump, in scroll: NSScrollView, final: Bool) -> Bool {
        guard pendingCaretJump === jump, scrollView === scroll, scroll.documentView === textView,
              !isDetachedFromEditorView, textView.window != nil,
              editRevision == jump.revision, selectedRange == jump.range, !textView.hasMarkedText(),
              let caret = insertionRect(jump.range, in: scroll), pendingCaretJump === jump
        else { return false }
        let clip = scroll.contentView
        if let origin = EditorCaretJump.correction(for: caret, in: clip.bounds) {
            let bounds = CGRect(origin: origin, size: clip.bounds.size)
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
        }
        if final, pendingCaretJump === jump {
            // Reflow may have changed the visible paragraphs at the same scroll offset.
            invalidateCurrentLinePresentation()
            caretJumpSettledObserver?()
        }
        return true
    }

    func insertionRect(_ insertion: NSRange, in scroll: NSScrollView) -> CGRect? {
        guard let location = contentStorage.location(contentStorage.documentRange.location,
                                                     offsetBy: insertion.location),
            let range = NSTextRange(location: location, end: location)
        else { return nil }

        // Use the actual insertion segment, which can be on a wrapped row
        // well below its paragraph's origin. Resolve just this one location.
        var segment: CGRect?
        layoutManager.enumerateTextSegments(
            in: range, type: .selection, options: [.rangeNotRequired]
        ) { _, frame, _, _ in
            segment = frame
            return false
        }
        guard let segment else { return nil }
        let clip = scroll.contentView
        let inset = textView.textContainerOrigin
        return clip.convert(segment.offsetBy(dx: inset.x, dy: inset.y), from: textView)
    }
}
