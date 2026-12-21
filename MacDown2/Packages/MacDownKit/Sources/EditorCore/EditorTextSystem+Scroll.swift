import AppKit
import QuartzCore

// MARK: - Selection / scroll (session restore seam)

public extension EditorTextSystem {
    /// The current selected range in UTF-16 offsets.
    var selectedRange: NSRange {
        get { textView.selectedRange() }
        set {
            cancelPendingExternalViewport()
            textView.setSelectedRange(newValue)
        }
    }

    /// The current vertical scroll offset of the clip view.
    var scrollOffset: CGFloat {
        get { scrollView?.contentView.bounds.origin.y ?? pendingScrollOffset ?? 0 }
        set {
            cancelPendingExternalViewport()
            pendingScrollOffset = newValue
            applyPendingScrollOffset()
        }
    }

    /// The UTF-16 offset of the character at the top-left of the visible rect.
    ///
    /// Returns `0` when the text view has no layout or is not installed in a
    /// scroll view. This is the editor side of the scroll-sync seam.
    var topVisibleUTF16Offset: Int {
        guard let scrollView else { return 0 }

        let clipOrigin = scrollView.contentView.bounds.origin
        // This is the same clip-view conversion used by the gutter's
        // visible-fragment enumeration. `convert(_:from:)` gives TextKit the
        // lookup coordinates for this mounted editor; subtracting
        // `textContainerInset` here would apply the inset twice and anchor a
        // reload above the reader's actual top line.
        let point = textView.convert(clipOrigin, from: scrollView.contentView)
        guard let fragment = layoutManager.textLayoutFragment(for: point) else {
            return 0
        }
        let documentStart = contentStorage.documentRange.location
        return contentStorage.offset(from: documentStart, to: fragment.rangeInElement.location)
    }

    /// The complete TextKit paragraphs intersecting the mounted viewport.
    /// A highlighter can use this as a bounded paint request without copying
    /// or scanning the document. Nil means layout cannot establish authority.
    var visibleUTF16Range: NSRange? {
        guard let scrollView else { return nil }
        let clip = scrollView.contentView.bounds
        guard !clip.isEmpty else { return nil }
        let top = textView.convert(clip.origin, from: scrollView.contentView)
        let bottom = textView.convert(NSPoint(x: clip.minX, y: clip.maxY), from: scrollView.contentView)
        guard let first = layoutManager.textLayoutFragment(for: top) else { return nil }
        let start = contentStorage.offset(
            from: contentStorage.documentRange.location, to: first.rangeInElement.location
        )
        let length = textView.textStorage?.length ?? 0
        guard start >= 0, start <= length else { return nil }
        let end: Int
        if let last = layoutManager.textLayoutFragment(for: bottom) {
            end = contentStorage.offset(
                from: contentStorage.documentRange.location, to: last.rangeInElement.endLocation
            )
        } else {
            // The lower edge may be in the blank area below the final text
            // fragment. Walk only a bounded number of nearby fragments and
            // use EOF only when the actual final fragment ends above that
            // edge. An unresolved mid-document layout remains unavailable.
            var finalEnd: Int?
            var count = 0
            layoutManager.enumerateTextLayoutFragments(
                from: first.rangeInElement.location, options: [.ensuresLayout]
            ) { fragment in
                count += 1
                let candidate = contentStorage.offset(
                    from: contentStorage.documentRange.location, to: fragment.rangeInElement.endLocation
                )
                guard count <= 512, candidate >= start,
                      candidate - start <= 65536,
                      candidate <= length,
                      fragment.layoutFragmentFrame.maxY <= bottom.y
                else { return false }
                if candidate == length {
                    finalEnd = candidate
                    return false
                }
                return true
            }
            guard let finalEnd else { return nil }
            end = finalEnd
        }
        guard end >= start, end <= length else { return nil }
        return NSRange(location: start, length: end - start)
    }

    /// Scrolls the given UTF-16 range into the visible rect.
    ///
    /// This is a thin seam over `NSTextView.scrollRangeToVisible(_:)` so the
    /// app target can drive editor scroll from the preview without depending
    /// on AppKit directly.
    ///
    /// Callers build the range from a *parsed* document's `SourceMap`, which
    /// trails the live text by up to one debounce interval. Delete a trailing
    /// section and sync inside that window and the range runs past the end of
    /// the text, so it is clamped here.
    ///
    /// Measured on macOS 26.6, `NSTextView.scrollRangeToVisible(_:)` clamps
    /// such a range internally rather than raising — so this is not a crash
    /// fix, and E08's plan (§2.3) is wrong to describe it as one. It is here
    /// to make the contract explicit and version-independent: a stale range
    /// scrolls to the end of the live text, by this code's decision rather
    /// than by an undocumented AppKit one.
    func scrollToVisible(utf16Range range: NSRange) {
        cancelPendingExternalViewport()
        syncFrameHeightToContent()
        let clamped = clampedToLiveText(range)
        retainNavigationFrame(to: clamped.location)
        textView.scrollRangeToVisible(clamped)
    }

    /// Places the selection at `range`, brings it on screen, and optionally
    /// flashes the native find indicator over it (D9 — the outline's jump).
    ///
    /// `range` is clamped to the live text, for the same reason as
    /// `scrollToVisible` above. Order matters: select → ensure layout for the
    /// range → scroll → flash. `showFindIndicator(for:)` draws from laid-out
    /// geometry, so flashing before layout puts it in the wrong place or
    /// drops it silently. `syncFrameHeightToContent()` runs first so the
    /// frame actually has somewhere to scroll into — see its doc comment.
    ///
    /// `animated` drives a short, easing scroll instead of an instant jump —
    /// used by the outline sidebar, where an instant snap read as jarring
    /// for a jump that can span most of the document. It falls back to the
    /// instant `scrollRangeToVisible(_:)` if no scroll view is attached yet
    /// or the target's layout fragment cannot be resolved.
    ///
    /// `completion` runs once the scroll has finished: once the animated
    /// scroll has reached its target, or straight away when not animated.
    func revealSelection(
        utf16Range range: NSRange, flash: Bool, animated: Bool = false,
        completion: (@MainActor @Sendable () -> Void)? = nil
    ) {
        cancelPendingExternalViewport()
        syncFrameHeightToContent()
        let clamped = clampedToLiveText(range)
        textView.setSelectedRange(clamped)
        ensureLayout(for: clamped)
        retainNavigationFrame(to: clamped.location)

        if animated, let scrollView, let targetFrame = layoutFragmentFrame(atUTF16Location: clamped.location) {
            if clamped.length == 0, lineIndex.utf16Length > ContentHeightMeter.estimationThreshold {
                pendingCaretJump = EditorCaretJump(range: clamped, revision: editRevision)
            }
            animateScroll(toY: targetFrame.minY, in: scrollView, completion: completion)
        } else {
            textView.scrollRangeToVisible(clamped)
            completion?()
        }

        if flash {
            textView.showFindIndicator(for: clamped)
        }
    }

    /// Clamps a range built against a stale snapshot to the live text length.
    ///
    /// Uses `NSString.length` — UTF-16 code units, the unit `NSRange` is in.
    /// `String.count` counts Characters and under-clamps on emoji and CJK,
    /// which is exactly where a stale range is most likely to be wrong.
    internal func clampedToLiveText(_ range: NSRange) -> NSRange {
        let length = (textView.string as NSString).length
        let location = min(max(0, range.location), length)
        let maxLength = length - location
        return NSRange(location: location, length: min(max(0, range.length), maxLength))
    }

    /// Duration of the outline sidebar's "reveal heading" scroll animation.
    /// Must match `ScrollSyncController.jumpAnimationDuration` — this module
    /// cannot import Preview to share that constant directly, and the
    /// controller's echo-suppression window during a jump is sized against
    /// it, so a mismatch here would let a mid-animation frame slip through
    /// and be misread as a fresh, genuine scroll.
    private static let jumpAnimationDuration: TimeInterval = 0.2

    /// Forces one layout fragment for the requested location. A distant
    /// fragment's absolute position can change as its neighbors are laid out.
    func layoutFragmentFrame(atUTF16Location utf16Location: Int) -> CGRect? {
        let documentStart = contentStorage.documentRange.location
        guard let location = contentStorage.location(documentStart, offsetBy: utf16Location) else {
            return nil
        }
        var frame: CGRect?
        layoutManager.enumerateTextLayoutFragments(from: location, options: [.ensuresLayout]) { fragment in
            frame = fragment.layoutFragmentFrame
            return false
        }
        return frame
    }

    /// Animates the scroll view's clip view to `targetY`, clamped to the
    /// document's actual scrollable range.
    private func animateScroll(
        toY targetY: CGFloat, in scrollView: NSScrollView, completion: (@MainActor @Sendable () -> Void)?
    ) {
        let jump = pendingCaretJump
        scrollView.contentView.wantsLayer = true
        let maxY = max(0, textView.frame.height - scrollView.contentView.bounds.height)
        let target = NSPoint(x: scrollView.contentView.bounds.origin.x, y: min(max(0, targetY), maxY))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.jumpAnimationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            scrollView.contentView.animator().setBoundsOrigin(target)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        guard completion != nil || jump != nil else { return }
        // Late frames on busy machines can outlast the nominal duration.
        // Wait for the target or a stationary clip before releasing the hold.
        Task { @MainActor [weak self, weak scrollView] in
            try? await Task.sleep(for: .seconds(Self.jumpAnimationDuration))
            var lastOrigin: NSPoint?
            var stillPolls = 0
            while let origin = scrollView?.contentView.bounds.origin {
                if let jump, self?.pendingCaretJump !== jump {
                    break
                }
                stillPolls = origin == lastOrigin ? stillPolls + 1 : 0
                guard abs(origin.y - target.y) > 0.5, stillPolls < 3 else { break }
                lastOrigin = origin
                try? await Task.sleep(for: .milliseconds(50))
            }
            if let jump, let scrollView {
                // Recheck through two more layout turns while this jump still owns the viewport.
                let lastPass = 2
                for pass in 0 ... lastPass {
                    if pass > 0 {
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                    guard self?.settleCaretJump(jump, in: scrollView, final: pass == lastPass) == true else { break }
                }
                if self?.pendingCaretJump === jump {
                    self?.pendingCaretJump = nil
                }
            }
            completion?()
        }
    }

    private func ensureLayout(for range: NSRange) {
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
    private func retainNavigationFrame(to location: Int) {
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

    /// Applies any pending scroll offset once the text view is inside a scroll
    /// view. Called by ``EditorView`` after mounting the text view.
    internal func applyPendingScrollOffset() {
        guard let scrollView, let offset = pendingScrollOffset else { return }
        var origin = scrollView.contentView.bounds.origin
        origin.y = offset
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        pendingScrollOffset = nil
    }

    /// New input supersedes both late jump corrections and disk reload passes.
    /// Keep unrelated session offsets and frame-height synchronization intact.
    internal func cancelPendingExternalViewport() {
        pendingCaretJump = nil
        guard pendingExternalViewport != nil else { return }
        pendingExternalViewport = nil
        pendingExternalViewportRevision = nil
        pendingScrollOffset = nil
    }

    internal func cancelExternalViewportForChangedSelection() {
        if let jump = pendingCaretJump, selectedRange != jump.range {
            pendingCaretJump = nil
        }
        guard !isPerformingProgrammaticTextUpdate,
              let snapshot = pendingExternalViewport,
              textView.selectedRanges.map(\.rangeValue) != [clampedToLiveText(snapshot.selectedRange)]
        else { return }
        cancelPendingExternalViewport()
    }

    /// Restore by source location once replacement layout is available.
    /// A raw offset alone can be clamped as the frame changes. Returns
    /// whether a final post-selection pass is needed.
    @discardableResult
    internal func applyPendingExternalViewport() -> Bool {
        guard let snapshot = pendingExternalViewport else { return false }
        guard pendingExternalViewportRevision == editRevision else {
            pendingExternalViewport = nil
            pendingExternalViewportRevision = nil
            // The raw offset belongs to the same superseded disk reload;
            // falling back to it would still move the reader after an edit.
            pendingScrollOffset = nil
            return false
        }
        guard let scrollView else { return false }

        guard let location = snapshot.topVisibleUTF16Offset,
              let frame = layoutFragmentFrame(atUTF16Location: location)
        else {
            pendingExternalViewport = nil
            pendingExternalViewportRevision = nil
            return false
        }

        pendingScrollOffset = nil
        let maxY = max(0, textView.frame.height - scrollView.contentView.bounds.height)
        var origin = scrollView.contentView.bounds.origin
        // The lookup point is already converted from the clip view, while
        // the fragment frame itself begins inside NSTextView's vertical inset.
        // Add that inset only when converting the frame back to a clip origin.
        let fragmentOffset = snapshot.topVisibleFragmentOffset ?? 0
        origin.y = min(max(0, frame.minY + textView.textContainerInset.height + fragmentOffset), maxY)
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        return true
    }

    /// Brings the frame height up to date off the back of an editing or
    /// caret-movement event, one run-loop turn later.
    ///
    /// Keyboard-driven caret movement and typing are entirely internal to
    /// `NSTextView` — they never flow through SwiftUI's `updateNSView`, so
    /// `syncFrameHeightToContent()` would otherwise never run for those paths
    /// and the frame would fall behind the content again. Cheap on the common
    /// path: the signature check inside no-ops once the frame has caught up.
    ///
    /// Deferred one run-loop turn because the delegate callbacks that drive
    /// this fire *during* `NSTextView`'s own handling, before it has finished
    /// updating its layout; measuring then reads a half-updated state.
    ///
    /// This deliberately does **not** scroll. An earlier version called
    /// `scrollRangeToVisible(selection)` here, which meant every selection
    /// change — including ones the user never initiated — yanked the viewport
    /// back to the caret, so scrolling away from the caret and releasing
    /// snapped straight back to it. `NSTextView` already scrolls to follow the
    /// caret on its own; all it ever needed from us was a frame tall enough
    /// to have somewhere to scroll to.
    func scheduleFrameHeightSync() {
        frameSyncTask?.cancel()
        frameSyncTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            syncFrameHeightToContent()
            let needsExternalViewportSettle = applyPendingExternalViewport()
            let externalViewportRevision = pendingExternalViewportRevision
            applyPendingScrollOffset()

            // Setting a replacement selection can trigger NSTextView's own
            // deferred visibility adjustment. Restore one more time after
            // that run-loop turn, but only if this is still the same disk
            // replacement; a later edit/reload must never inherit it.
            guard needsExternalViewportSettle else { return }
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                return
            }
            guard !Task.isCancelled,
                  externalViewportRevision == editRevision
            else { return }
            syncFrameHeightToContent()
            _ = applyPendingExternalViewport()
            pendingExternalViewport = nil
            pendingExternalViewportRevision = nil
        }
    }
}
