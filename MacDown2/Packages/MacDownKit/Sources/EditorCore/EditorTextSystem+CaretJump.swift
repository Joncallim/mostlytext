import AppKit
import QuartzCore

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
    let restoredSelection: EditorSelectionSet?
    let documentMove: Bool
    weak var observer: EditorView.Coordinator?

    init(
        scroll: NSScrollView, revision: UInt64, restoring selection: EditorSelectionSet? = nil,
        documentMove: Bool = false
    ) {
        self.documentMove = documentMove
        restoredSelection = selection
        self.scroll = scroll
        self.revision = revision
    }
}

extension EditorTextSystem {
    /// Reserve this reveal before the first viewport read. Resolving
    /// visible fragments can itself call back into the editor.
    func beginSourceReveal(
        at offset: Int, restoring selection: EditorSelectionSet? = nil, documentMove: Bool = false
    ) -> EditorSourceReveal? {
        // Reapplying the frame can synchronously start a newer navigation
        // even when the meter measured the document paragraph by paragraph.
        guard let length = textView.textStorage?.length, length > 0,
              offset <= length, let scrollView,
              !isDetachedFromEditorView, textView.window != nil, !textView.hasMarkedText()
        else { return nil }
        let reveal = EditorSourceReveal(
            scroll: scrollView, revision: editRevision, restoring: selection, documentMove: documentMove
        )
        sourceReveal = reveal
        return reveal
    }

    /// Prepare a nonselecting scroll. Only an estimated, distant paragraph
    /// needs a viewport relocation and the follow-up scroll it requests.
    func locateDistantParagraph(at offset: Int, for reveal: EditorSourceReveal) -> Bool {
        // NSScrollView.documentView itself reads the clip view. Check
        // the mount only after installing the cancellable request.
        guard ownsReveal(reveal), let length = textView.textStorage?.length else { return false }
        guard length > ContentHeightMeter.estimationThreshold else {
            // An edit above the destination can leave the old line wraps in
            // the mounted view even when the new frame height is correct.
            // Finish pending view layout before AppKit computes the scroll.
            // The caller rechecks ownership before touching the frame.
            textView.layoutSubtreeIfNeeded()
            return false
        }
        guard offset < length else { return false }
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
        // Asking for the mounted document can synchronously change
        // focus without moving the selection. Read that boundary first.
        reveal.scroll.documentView === textView && ownsMountedReveal(reveal)
    }

    /// A column check has already read the mount. Reading its clip again
    /// after validating the bounds could let a newer scroll go unnoticed.
    func ownsMountedReveal(_ reveal: EditorSourceReveal) -> Bool {
        guard scrollView === reveal.scroll, !isDetachedFromEditorView, textView.window != nil,
              !textView.hasMarkedText() else { return false }
        if let restored = reveal.restoredSelection, !ownsPrimary(restored) {
            return false
        }
        return editRevision == reveal.revision && sourceReveal === reveal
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

    /// AppKit can return the first selected word even when an edit
    /// started on a later one. The complete set identifies that primary.
    private func ownsPrimary(_ selection: EditorSelectionSet) -> Bool {
        selectionSet == selection && textView.window?.firstResponder === textView
    }

    func revealSource(_ range: NSRange, restoring selection: EditorSelectionSet?, documentMove: Bool = false) {
        cancelPendingExternalViewport()
        let revision = editRevision
        let clamped = clampedToLiveText(range)
        let destination = beginSourceReveal(at: clamped.location, restoring: selection, documentMove: documentMove)
        defer { finishSourceReveal(destination) }
        func isCurrent() -> Bool {
            destination.map(ownsReveal) ?? (selection == nil && editRevision == revision)
        }
        let relocated = destination.map { locateDistantParagraph(at: clamped.location, for: $0) } ?? false
        guard isCurrent() else { return }
        syncFrameHeightToContent()
        guard isCurrent() else { return }
        retainNavigationFrame(to: clamped.location)
        guard isCurrent() else { return }
        textView.scrollRangeToVisible(clamped)

        // The first reveal can replace estimates for thousands of paragraphs.
        // Correct once inside this command. Every layout or frame change can
        // synchronously trigger newer navigation or tear down the mount.
        // Undo can replace an entire viewport of wrapped text even
        // below the document size threshold for distant relocation.
        guard relocated || selection != nil else {
            correctWrappedJump(to: clamped, during: destination)
            return
        }
        guard isCurrent() else { return }
        layoutManager.textViewportLayoutController.layoutViewport()
        guard isCurrent() else { return }
        retainNavigationFrame(to: clamped.location)
        guard isCurrent() else { return }
        // NSTextView may still have an outstanding layout after the
        // controller updated its fragments. Finish that before the final scroll.
        textView.layoutSubtreeIfNeeded()
        guard isCurrent() else { return }
        textView.scrollRangeToVisible(clamped)
        if selection != nil, let destination, isCurrent() {
            settleImmediateInsertion(clamped, during: destination)
        }
        if documentMove || (selection == nil && relocated), let destination, ownsReveal(destination) {
            caretJumpSettledObserver?()
        }
    }

    /// Tiling can replace the wrap estimate during a native scroll. Asking
    /// AppKit to repeat it can also leave a fractional edge clipped. Use the
    /// measured insertion for one synchronous correction while we own it.
    /// For a restored group, measure only the start of the primary
    /// range. Its paragraph can be visible while its wrapped row is not.
    func settleImmediateInsertion(_ target: NSRange, during reveal: EditorSourceReveal?) {
        guard let reveal, sourceReveal === reveal,
              target.length == 0 || reveal.restoredSelection?.primaryRange == target else { return }
        let scroll = reveal.scroll
        let clip = scroll.contentView
        let width = textView.textContainer?.size.width
        func isCurrent(in measured: NSRect? = nil) -> Bool {
            // Reading the mount or clip can itself finish a resize. Even
            // without an edit, a different wrap width moves the insertion.
            guard scroll.contentView === clip, ownsReveal(reveal) else { return false }
            if let measured, clip.bounds != measured {
                return false
            }
            if let restored = reveal.restoredSelection {
                guard restored.primaryRange == target, ownsPrimary(restored) else { return false }
            } else if selectedRange != target {
                return false
            }
            return textView.textContainer?.size.width == width && sourceReveal === reveal
        }
        let context = EditorAttachmentScrollView.RevealContext(
            clip: clip, generation: (scroll as? EditorAttachmentScrollView)?.rowGeneration
        )
        guard isCurrent(), let caret = insertionRect(target, in: scroll), isCurrent() else { return }
        let visible = clip.bounds
        // Only one owner may move the horizontal origin. In an unwrapped
        // editor, the column path also covers ruler insets and a narrow frame.
        let column = reveal.restoredSelection != nil && textView.isHorizontallyResizable
        defer {
            preserveVisibleInsertion(reveal: reveal, target: target, caret: caret, context: context) {
                isCurrent(in: $0)
            }
        }
        if column, caret.minY >= visible.minY, caret.maxY <= visible.maxY {
            guard isCurrent(in: visible) else { return }
            revealColumn(target, at: target.location, owner: .transaction(reveal))
            return
        }
        guard var origin = EditorCaretJump.correction(for: caret, in: visible), isCurrent(in: visible) else { return }
        if column {
            origin.x = visible.minX
        }

        // A line already partly in view needs just the missing edge, not a
        // full line of context. A distant jump keeps its normal context.
        if caret.height <= visible.height, caret.maxY > visible.minY, caret.minY < visible.maxY {
            origin.y = min(caret.minY, max(visible.minY, caret.maxY - visible.height))
        }

        let proposed = clip.constrainBoundsRect(CGRect(origin: origin, size: visible.size))
        guard isCurrent(in: visible) else { return }
        clip.scroll(to: proposed.origin)
        guard isCurrent() else { return }
        scroll.reflectScrolledClipView(clip)
        if column, isCurrent(in: proposed) {
            revealColumn(target, at: target.location, owner: .transaction(reveal))
        }
    }

    /// The correction above can be what brings the row fully into view.
    /// Capture the final bounds only if this command still owns the caret.
    private func preserveVisibleInsertion(
        reveal: EditorSourceReveal, target: NSRange, caret: CGRect,
        context: EditorAttachmentScrollView.RevealContext, current: (NSRect) -> Bool
    ) {
        guard reveal.restoredSelection?.isMultiple != true,
              target.length == 0, target.location == textView.textStorage?.length,
              !textView.isHorizontallyResizable, let attachment = reveal.scroll as? EditorAttachmentScrollView
        else { return }
        let visible = context.clip.bounds
        let bottom = caret.maxY + textView.textContainerInset.height
        guard caret.height > 0, caret.minY >= visible.minY, caret.maxY <= visible.maxY, current(visible)
        else { return }
        // A keyboard jump guards the exact selection for focus and column
        // ownership. Its row can still change after the edit height pass.
        if reveal.restoredSelection != nil, !reveal.documentMove {
            attachment.keepVisibleEnd(target, in: visible, bottom: bottom, owner: self)
        } else {
            attachment.keepRevealedEnd(target, rect: caret, in: visible, owner: self, context: context)
        }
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

    /// At document end there is no following fragment to enumerate. Use
    /// the insertion segment instead, so the jump still owns its correction
    /// when the last paragraph finishes wrapping at a new width.
    func animationTarget(for range: NSRange, in scroll: NSScrollView) -> CGFloat? {
        if range.location > 0, range.location == textView.textStorage?.length {
            return insertionRect(range, in: scroll)?.minY
        }
        return layoutFragmentFrame(atUTF16Location: range.location)?.minY
    }

    /// Return a target only after the clip accepts this animation. The caller
    /// retains responsibility for synchronous completion on cancellation.
    func startAnimation(
        to targetY: CGFloat, in scrollView: NSScrollView, jump: EditorCaretJump?,
        reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
        current: () -> Bool
    ) -> NSPoint? {
        let clip = scrollView.contentView
        clip.wantsLayer = true
        let maxY = max(0, textView.frame.height - clip.bounds.height)
        let target = NSPoint(x: clip.bounds.origin.x, y: min(max(0, targetY), maxY))
        var started = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0 : Self.jumpAnimationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            let animator = reduceMotion ? nil : clip.animator()
            // Resolving the clip can synchronously switch to a different request.
            guard scrollView.contentView === clip, current(),
                  jump.map({ selectedRange == $0.range && pendingCaretJump === $0 }) ?? true else { return }
            started = true
            if let animator {
                animator.setBoundsOrigin(target)
            } else {
                // Keep the jump's ownership and settling checks even when
                // macOS asks for an immediate change of position.
                clip.scroll(to: target)
            }
            scrollView.reflectScrolledClipView(clip)
        }
        guard started else {
            if let jump, pendingCaretJump === jump {
                pendingCaretJump = nil
            }
            return nil
        }
        return target
    }

    /// Check the start of the original selection, even for a multiline hit.
    /// No selection change, text edit or ordinary frame sync starts this work.
    func settleCaretJump(_ jump: EditorCaretJump, in scroll: NSScrollView, final: Bool) -> Bool {
        func isCurrent() -> Bool {
            scroll.documentView === textView && scrollView === scroll && textView.window != nil &&
                !isDetachedFromEditorView && editRevision == jump.revision && selectedRange == jump.range &&
                !textView.hasMarkedText() && pendingCaretJump === jump
        }

        guard isCurrent(), let caret = insertionRect(jump.range, in: scroll), isCurrent() else { return false }
        let clip = scroll.contentView
        if let origin = EditorCaretJump.correction(for: caret, in: clip.bounds) {
            let bounds = CGRect(origin: origin, size: clip.bounds.size)
            let constrained = clip.constrainBoundsRect(bounds)
            guard isCurrent() else { return false }
            clip.scroll(to: constrained.origin)
            guard isCurrent() else { return false }
            scroll.reflectScrolledClipView(clip)
        }
        // Reflow can finish after the previous frame sync. Leave room
        // for the final empty row without scrolling past the match.
        if isCurrent(), let tail = visibleTrailingHeight {
            let required = tail + textView.textContainerInset.height * 2
            if required.isFinite, required > textView.frame.height, isCurrent() {
                textView.frame.size.height = required
            }
        }
        if final, isCurrent() {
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
