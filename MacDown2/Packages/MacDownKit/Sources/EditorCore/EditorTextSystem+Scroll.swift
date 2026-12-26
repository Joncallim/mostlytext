import AppKit

// MARK: - Selection / scroll (session restore seam)

public extension EditorTextSystem {
    /// The current selected range in UTF-16 offsets.
    var selectedRange: NSRange {
        get { textView.selectedRange() }
        set {
            cancelPendingExternalViewport()
            selectSingleRange(newValue)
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
            // accept a final fragment touching that edge, including an
            // empty final row. Never infer EOF from an unresolved point.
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
                      fragment.layoutFragmentFrame.minY <= bottom.y
                else { return false }
                if candidate == length {
                    finalEnd = candidate
                    return false
                }
                return fragment.layoutFragmentFrame.maxY <= bottom.y
            }
            guard let finalEnd else { return nil }
            end = finalEnd
        }
        guard end >= start, end <= length else { return nil }
        return NSRange(location: start, length: end - start)
    }

    /// Reveal a UTF-16 range without changing selection. Preview's parsed
    /// source map can lag a deletion, so clamp to the live storage first.
    /// The same path reveals the primary hit of a multi-selection.
    func scrollToVisible(utf16Range range: NSRange) {
        cancelPendingExternalViewport()
        let revision = editRevision
        let clamped = clampedToLiveText(range)
        let destination = beginSourceReveal(at: clamped.location)
        defer { finishSourceReveal(destination) }
        func isCurrent() -> Bool {
            destination.map(ownsReveal) ?? (editRevision == revision)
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
        guard relocated, isCurrent() else { return }
        layoutManager.textViewportLayoutController.layoutViewport()
        guard isCurrent() else { return }
        retainNavigationFrame(to: clamped.location)
        guard isCurrent() else { return }
        // NSTextView may still have an outstanding layout after the
        // controller updated its fragments. Finish that before the final scroll.
        textView.layoutSubtreeIfNeeded()
        guard isCurrent() else { return }
        textView.scrollRangeToVisible(clamped)
    }

    /// Select and reveal a clamped range. Resolve layout before scrolling
    /// or flashing the native find indicator. Animated Find and outline jumps use a
    /// separate correction while Preview suppresses scroll feedback. With
    /// no scroll view or fragment, fall back to an immediate reveal.
    func revealSelection(
        utf16Range range: NSRange, flash: Bool, animated: Bool = false,
        completion: (@MainActor @Sendable () -> Void)? = nil
    ) {
        cancelPendingExternalViewport()
        let revision = editRevision
        let clamped = clampedToLiveText(range)
        let reveal = beginSourceReveal(at: clamped.location)
        var awaitingAnimation = false
        defer {
            finishSourceReveal(reveal)
            if !awaitingAnimation {
                completion?()
            }
        }
        func isCurrent() -> Bool {
            reveal.map(ownsReveal) ?? (editRevision == revision)
        }
        syncFrameHeightToContent()
        guard isCurrent() else { return }
        selectSingleRange(clamped)
        guard isCurrent() else { return }
        ensureLayout(for: clamped)
        guard isCurrent() else { return }
        retainNavigationFrame(to: clamped.location)
        guard isCurrent() else { return }

        if animated, let scrollView, let targetY = animationTarget(for: clamped, in: scrollView) {
            guard isCurrent() else { return }
            // Both a caret and a nonempty Find result can move while wrapping settles.
            if reveal != nil {
                pendingCaretJump = EditorCaretJump(range: clamped, revision: revision)
            }
            awaitingAnimation = animateScroll(
                toY: targetY, in: scrollView, current: isCurrent, completion: completion
            )
        } else if isCurrent() {
            textView.scrollRangeToVisible(clamped)
            settleImmediateInsertion(clamped, during: reveal)
        }
        if flash, isCurrent() {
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
    internal static let jumpAnimationDuration: TimeInterval = 0.2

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
        toY targetY: CGFloat, in scrollView: NSScrollView, current: () -> Bool,
        completion: (@MainActor @Sendable () -> Void)?
    ) -> Bool {
        let jump = pendingCaretJump
        guard let target = startAnimation(to: targetY, in: scrollView, jump: jump, current: current)
        else { return false }
        guard completion != nil || jump != nil else { return true }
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
        return true
    }

    /// New input supersedes both late jump corrections and disk reload passes.
    /// Keep unrelated session offsets and frame-height synchronization intact.
    internal func cancelPendingExternalViewport() {
        (scrollView as? EditorAttachmentScrollView)?.cancelResizeCorrection()
        redrawAnchor = nil
        pendingCaretJump = nil
        sourceReveal = nil
        guard pendingExternalViewport != nil || isRestoringReadingPosition else { return }
        readingRequest = nil
        pendingExternalViewport = nil
        pendingExternalViewportRevision = nil
        pendingScrollOffset = nil
    }

    internal func cancelExternalViewportForChangedSelection() {
        (scrollView as? EditorAttachmentScrollView)?.selectionDidChange(in: textView)
        cancelRedrawForChangedSelection()
        if let jump = pendingCaretJump, selectedRange != jump.range {
            pendingCaretJump = nil
        }
        guard !isPerformingProgrammaticTextUpdate,
              let snapshot = pendingExternalViewport,
              textView.selectedRanges.map(\.rangeValue) != [clampedToLiveText(snapshot.selectedRange)]
        else { return }
        cancelPendingExternalViewport()
    }

    /// Restore by source location after layout, or bound the saved clip offset.
    /// Returns whether a final post-selection pass is needed.
    @discardableResult
    internal func applyPendingExternalViewport() -> Bool {
        guard let snapshot = pendingExternalViewport else { return false }
        guard pendingExternalViewportRevision == editRevision else {
            readingRequest = nil
            pendingExternalViewport = nil
            pendingExternalViewportRevision = nil
            // A superseded reload also loses its raw fallback.
            pendingScrollOffset = nil
            return false
        }
        guard let scrollView else { return false }

        let request = readingRequest
        let measured = snapshot.topVisibleUTF16Offset.flatMap { layoutFragmentFrame(atUTF16Location: $0) }
        let clip = scrollView.contentView
        let bounds = clip.bounds
        let inset = textView.textContainerInset.height
        let maxY = max(0, textView.frame.height - bounds.height)
        // Both fragment and clip reads can deliver newer input.
        guard scrollView.contentView === clip, self.scrollView === scrollView,
              pendingExternalViewportRevision == editRevision, pendingExternalViewport == snapshot,
              request == readingRequest else { return false }
        guard let frame = measured else {
            // NSClipView.scroll(to:) can leave a shorter document off screen.
            pendingScrollOffset = pendingScrollOffset.map { min($0, maxY) }
            pendingExternalViewport = nil
            pendingExternalViewportRevision = nil
            return false
        }

        pendingScrollOffset = nil
        var origin = bounds.origin
        // The lookup point is already converted from the clip view, while
        // the fragment frame itself begins inside NSTextView's vertical inset.
        // Add that inset only when converting the frame back to a clip origin.
        var fragmentOffset = snapshot.topVisibleFragmentOffset ?? 0
        if request != nil, fragmentOffset >= frame.height || fragmentOffset < -inset {
            // A shorter wrap must not push the reader into another paragraph.
            fragmentOffset = 0
        }
        origin.y = min(max(0, frame.minY + inset + fragmentOffset), maxY)
        clip.scroll(to: origin)
        guard self.scrollView === scrollView, clip.enclosingScrollView === scrollView,
              pendingExternalViewportRevision == editRevision, pendingExternalViewport == snapshot,
              request == readingRequest else { return false }
        scrollView.reflectScrolledClipView(clip)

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
    /// Apply only an outstanding viewport request. Never reveal the
    /// selection just because the frame changed. That used to pull the
    /// reader back to the caret whenever a scroll ended. NSTextView
    /// already follows the caret during normal typing.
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
            let request = readingRequest
            guard canSettleReadingPosition() else { return }
            let savedSelection = pendingReadingPosition?.selectedRange
            let needsExternalViewportSettle = applyPendingExternalViewport()
            guard !Task.isCancelled, request == readingRequest else { return }
            let externalViewportRevision = pendingExternalViewportRevision
            applyPendingScrollOffset()

            // Setting a replacement selection can trigger NSTextView's own
            // deferred visibility adjustment. Restore one more time after
            // that run-loop turn, but only if this is still the same disk
            // replacement; a later edit/reload must never inherit it.
            guard needsExternalViewportSettle else {
                finishReadingPosition(request, selection: savedSelection)
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                return
            }
            guard !Task.isCancelled,
                  externalViewportRevision == editRevision,
                  request == readingRequest else { return }
            syncFrameHeightToContent()
            guard !Task.isCancelled, request == readingRequest, canSettleReadingPosition() else { return }
            _ = applyPendingExternalViewport()
            guard !Task.isCancelled, request == readingRequest else { return }
            pendingExternalViewport = nil
            pendingExternalViewportRevision = nil
            finishReadingPosition(request, selection: savedSelection)
        }
    }
}
