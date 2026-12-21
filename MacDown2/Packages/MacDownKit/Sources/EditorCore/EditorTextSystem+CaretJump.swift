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

extension EditorTextSystem {
    /// Runs within the explicit animation's existing Preview echo hold.
    /// No selection change, text edit or ordinary frame sync starts this work.
    func settleCaretJump(_ jump: EditorCaretJump, in scroll: NSScrollView, final: Bool) -> Bool {
        guard pendingCaretJump === jump, scrollView === scroll, scroll.documentView === textView,
              !isDetachedFromEditorView, textView.window != nil,
              editRevision == jump.revision, selectedRange == jump.range, !textView.hasMarkedText(),
              let location = contentStorage.location(contentStorage.documentRange.location,
                                                     offsetBy: jump.range.location),
              let range = NSTextRange(location: location, end: location)
        else { return false }

        // Use the actual insertion segment, which can be on a wrapped row
        // well below its paragraph's origin. Resolve just this one location.
        var segment: CGRect?
        layoutManager.enumerateTextSegments(
            in: range, type: .selection, options: [.rangeNotRequired]
        ) { _, frame, _, _ in
            segment = frame
            return false
        }
        guard let segment else { return false }
        let clip = scroll.contentView
        let inset = textView.textContainerOrigin
        let caret = clip.convert(segment.offsetBy(dx: inset.x, dy: inset.y), from: textView)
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
}
