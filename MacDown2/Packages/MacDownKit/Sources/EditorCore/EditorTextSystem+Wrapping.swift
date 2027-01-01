import AppKit

/// Only a caret or selection that was in view before line wrapping
/// changed can move the reader when the new line fragments settle.
@MainActor
final class EditorWrapSelection {
    weak var window: NSWindow?
    weak var scroll: NSScrollView?
    let range: NSRange
    let revision: UInt64
    let generation: UInt64

    init(view: EditorTextView, scroll: NSScrollView, revision: UInt64) {
        self.scroll = scroll
        window = view.window
        range = view.selectedRange()
        self.revision = revision
        generation = view.markedStorageGeneration
    }
}

extension EditorTextSystem {
    func rememberVisibleSelection(in scroll: NSScrollView) {
        wrapSelection = nil
        guard let view = textView as? EditorTextView, canApplyCommandEdit,
              view.window?.firstResponder === view, scrollView === scroll else { return }
        let target = EditorWrapSelection(view: view, scroll: scroll, revision: editRevision)
        wrapSelection = target
        let clip = scroll.contentView
        let bounds = clip.bounds
        let inset = clip.contentInsets
        // Never ask TextKit to lay out a distant selection to find out
        // whether it used to be visible. The final insertion belongs to
        // the last fragment, but its index is just past the final character.
        guard ownsWrapSelection(target), let length = view.textStorage?.length, length > 0,
              target.range.location <= length,
              let location = contentStorage.location(contentStorage.documentRange.location,
                                                     offsetBy: min(target.range.location, length - 1)),
              layoutManager.textLayoutFragment(for: location)?.state == .layoutAvailable,
              let caret = insertionRect(target.range, in: scroll), caret.height > 0,
              caret.minX >= bounds.minX + max(0, inset.left), caret.minX < bounds.maxX - max(0, inset.right),
              caret.midY >= bounds.minY + max(0, inset.top), caret.midY < bounds.maxY - max(0, inset.bottom),
              clip.bounds == bounds, ownsWrapSelection(target) else {
            if wrapSelection === target {
                wrapSelection = nil
            }
            return
        }
    }

    /// Tracking the text view's width does not shrink a frame that was
    /// widened for a long unwrapped row. Fit the frame to the actual clip,
    /// excluding any ruler or scroller that overlays it.
    func wrappingDidChange(in scroll: NSScrollView) {
        guard scrollView === scroll, scroll.documentView === textView, !isDetachedFromEditorView else { return }
        if !textView.isHorizontallyResizable {
            let clip = scroll.contentView
            let inset = clip.contentInsets
            let left = max(0, inset.left)
            let width = clip.bounds.width - left - max(0, inset.right)
            if width > 0, width.isFinite, scrollView === scroll, !textView.isHorizontallyResizable {
                textView.frame.size.width = width
                let bounds = clip.bounds
                if scrollView === scroll, !textView.isHorizontallyResizable, bounds.minX != -left {
                    clip.scroll(to: NSPoint(x: -left, y: bounds.minY))
                    scroll.reflectScrolledClipView(clip)
                }
            }
        }
        scheduleFrameHeightSync()
    }

    func finishWrapping() {
        guard !Task.isCancelled, let target = wrapSelection else { return }
        defer {
            if wrapSelection === target {
                wrapSelection = nil
            }
        }
        guard ownsWrapSelection(target),
              let reveal = beginSourceReveal(at: target.range.location, restoring: .init(single: target.range))
        else { return }
        defer { finishSourceReveal(reveal) }
        // A selected range can span the entire document. Reveal only the
        // original leading insertion, without changing the selection.
        _ = locateDistantParagraph(at: target.range.location, for: reveal)
        guard ownsReveal(reveal) else { return }
        textView.scrollRangeToVisible(NSRange(location: target.range.location, length: 0))
        guard ownsReveal(reveal) else { return }
        layoutManager.textViewportLayoutController.layoutViewport()
        guard ownsReveal(reveal) else { return }
        settleImmediateInsertion(target.range, during: reveal)
    }

    /// Even a measured document can gain wrapped rows while AppKit reveals
    /// a distant match. If it clamped against the old bottom, consume the
    /// new measurement once during this same nonselecting command.
    func correctWrappedJump(to target: NSRange, during reveal: EditorSourceReveal?) {
        guard let reveal, ownsReveal(reveal), let length = textView.textStorage?.length,
              length <= ContentHeightMeter.estimationThreshold else { return }
        let scroll = reveal.scroll
        let bounds = scroll.contentView.bounds
        let height = textView.frame.height
        guard bounds.maxY + textView.textContainerInset.height >= height, ownsReveal(reveal) else { return }
        let needed = max(measuredContentHeight, layoutHeight)
        guard needed > height, needed.isFinite, ownsReveal(reveal), textView.frame.height == height else { return }
        textView.frame.size.height = needed
        guard ownsReveal(reveal) else { return }
        textView.scrollRangeToVisible(target)
    }

    private func ownsWrapSelection(_ target: EditorWrapSelection) -> Bool {
        guard let view = textView as? EditorTextView, let scroll = target.scroll, let window = target.window,
              scroll.documentView === view, scrollView === scroll, view.window === window,
              window.firstResponder === view, canApplyCommandEdit, !isHandlingMarkedBackspace,
              !isApplyingMultiRangeTransaction, view.selectedRanges.count == 1,
              storedSelectionSet?.isMultiple != true, view.selectedRange() == target.range,
              view.markedStorageGeneration == target.generation, editRevision == target.revision,
              pendingExternalViewport == nil, pendingScrollOffset == nil, readingRequest == nil,
              pendingCaretJump == nil, pendingInsertionReveal == nil, sourceReveal == nil else { return false }
        return wrapSelection === target
    }
}

extension EditorAttachmentScrollView {
    /// A sidebar or split change can invalidate every estimated row. Keep
    /// the visible selection from before the first of several widths.
    func prepareForWidthChange(from old: NSSize, to new: NSSize) {
        guard old.width != new.width, old.width > 0, new.width > 0, old.width.isFinite, new.width.isFinite,
              let view = documentView as? EditorTextView, !view.isHorizontallyResizable,
              let system = view.owningSystem, system.scrollView === self else { return }
        if system.wrapSelection == nil {
            system.rememberVisibleSelection(in: self)
        }
        if system.wrapSelection != nil {
            system.scheduleFrameHeightSync()
        }
    }
}
