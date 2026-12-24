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
        guard let length = textView.textStorage?.length, length > ContentHeightMeter.estimationThreshold,
              offset < length, let scrollView,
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
        guard ownsReveal(reveal) else { return false }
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

    func ensureLayout(for range: NSRange) {
        let documentStart = contentStorage.documentRange.location
        guard let start = contentStorage.location(documentStart, offsetBy: range.location),
              let end = contentStorage.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end)
        else {
            return
        }
        layoutManager.ensureLayout(for: textRange)
    }

    /// TextKit 2 may estimate an offscreen fragment beyond the current frame
    /// on a very large source. The frame must cover the observed target before
    /// AppKit clamps an explicit scroll or outline reveal against its height.
    func retainNavigationFrame(to location: Int) {
        guard (textView.textStorage?.length ?? 0) > ContentHeightMeter.estimationThreshold,
              let scrollView,
              let target = layoutFragmentFrame(atUTF16Location: location)
        else { return }
        let needed = target.maxY + textView.textContainerInset.height
            + scrollView.contentView.bounds.height
        guard needed.isFinite, needed > measuredContentHeight else { return }
        measuredContentHeight = needed
        textView.frame.size.height = needed
    }

    /// A changing scrollbar can replace the wrap estimate while AppKit
    /// scrolls. Measure the selected insertion and allow at most one more
    /// native scroll on this turn. Never follow subsequent typing or layout.
    func settleImmediateInsertion(_ target: NSRange, during reveal: EditorSourceReveal?) {
        guard target.length == 0, let reveal else { return }
        func isCurrent() -> Bool {
            ownsReveal(reveal) && selectedRange == target
        }
        guard isCurrent(), let caret = insertionRect(target, in: reveal.scroll), isCurrent() else { return }
        let visible = reveal.scroll.contentView.bounds
        guard EditorCaretJump.correction(for: caret, in: visible) != nil, isCurrent() else { return }
        textView.scrollRangeToVisible(target)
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
