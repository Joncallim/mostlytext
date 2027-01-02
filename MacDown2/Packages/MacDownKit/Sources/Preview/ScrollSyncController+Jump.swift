import Foundation

/// A preview block and the caller's progress (0...1) through it, computed
/// directly from source line positions rather than recovered from a
/// document-wide scroll fraction. See ``ScrollSyncController/targetPreviewBlock``
/// for why the distinction matters.
public struct PreviewBlockTarget: Equatable {
    public let blockIndex: Int
    public let localProgress: Double
    /// A Preview-driven reading position, in points after this block's top.
    /// Unlike `localProgress`, it must account for viewport height at scroll time.
    public let offsetWithinBlock: Double?

    public init(blockIndex: Int, localProgress: Double, offsetWithinBlock: Double? = nil) {
        self.blockIndex = blockIndex
        self.localProgress = localProgress
        self.offsetWithinBlock = offsetWithinBlock
    }
}

// MARK: - Outline "reveal heading" jump

public extension ScrollSyncController {
    /// A different editor line can still fall inside the same block.
    /// Suppress the immediate echo as usual, but never reapply an earlier
    /// line's pixel offset to that new line at the next layout. While the
    /// editor fulfills a Preview request, its clip can still be settling.
    internal func rememberEditorProgress(_ line: Int) {
        if targetSourceLine == nil, lastVisibleSourceLine != line {
            lastPreviewLocalOffset = nil
        }
        lastVisibleSourceLine = line
    }

    internal func rememberPreviewProgress(offset: Double, blockIndex: Int) {
        let blockHeight = height(for: blockIndex)
        lastPreviewLocalOffset = blockHeight > 0
            ? min(max(offset - offsetUpTo(blockIndex: blockIndex), 0), blockHeight)
            : nil
    }

    /// Returns the preview scroll fraction (0...1) for the given editor line.
    func previewFraction(forLine line: Int) -> Double? {
        guard let target = blockTarget(forLine: line) else { return nil }
        let total = totalHeight
        guard total > 0 else { return nil }

        let offset = offsetUpTo(blockIndex: target.blockIndex)
        let blockHeight = height(for: target.blockIndex)
        return (offset + blockHeight * target.localProgress) / total
    }

    /// The block containing `line` and the caller's progress (0...1) through
    /// it, computed straight from line positions with no reference to
    /// `totalHeight`. See ``ScrollSyncController/targetPreviewBlock`` for why
    /// publishing this directly — rather than recovering it by
    /// re-dividing/multiplying a `previewFraction(forLine:)` result —
    /// matters.
    func blockTarget(forLine line: Int) -> PreviewBlockTarget? {
        guard let blockIndex = blockIndex(forLine: line) else { return nil }
        let entry = entry(forBlockIndex: blockIndex)
        let progress = localProgress(in: entry?.lineRange ?? (line ... line), for: line)
        return PreviewBlockTarget(blockIndex: blockIndex, localProgress: progress)
    }

    /// Duration of the outline sidebar's "reveal heading" scroll animation.
    /// `TextualMarkdownPreview` uses this directly for its own (SwiftUI)
    /// animation. `EditorTextSystem.revealSelection`'s AppKit animation
    /// cannot import this module, so it keeps its own matching constant —
    /// see the comment there for why they must stay equal.
    static let jumpAnimationDuration: TimeInterval = 0.2

    /// How long `editorDidScroll(toLine:)` and `previewContentOffsetDidChange(_:)`
    /// ignore every report after `jump(toLine:)`. Must be at least
    /// `jumpAnimationDuration` — the slower side's mid-animation frames are
    /// still arriving until then — plus a small buffer for notification lag,
    /// or a stray frame could still slip through before this window closes.
    internal static let jumpSettleWindow: Duration = .seconds(jumpAnimationDuration) + .milliseconds(60)

    /// Drives the outline sidebar's "reveal heading" jump: publishes an
    /// animated preview scroll target computed directly from `line`, and
    /// opens `isJumping` so the echo/sync machinery ignores every report
    /// for the duration of both sides' jump animations.
    ///
    /// The editor side is driven separately, directly by the caller
    /// (`EditorTextSystem.revealSelection(..., animated: true)`) with the
    /// same source line, rather than deriving its target by reading back
    /// where the other landed — that round trip is what made a jump this
    /// large fragile, since an animated scroll reports many intermediate
    /// positions and, without `isJumping`, each would look like a fresh
    /// scroll to chase instead of the jump's actual target.
    func jump(toLine line: Int) {
        jumpSettleDeadline = now() + Self.jumpSettleWindow
        guard let blockIndex = blockIndex(forLine: line) else { return }
        lastVisibleSourceLine = line
        lastPreviewLocalOffset = nil

        lastPreviewDrivenBlockIndex = nil
        lastEditorDrivenBlockIndex = blockIndex
        recordRequest(blockIndex, into: &recentEditorRequestedBlocks)
        animatesNextPreviewScroll = true
        targetPreviewFraction = previewFraction(forLine: line)
        targetPreviewBlock = blockTarget(forLine: line)
    }

    /// Longest that ``holdJumpUntilEditorSettles()`` keeps ``isJumping``
    /// true, in case the editor's animation never reports that it ended.
    /// Generous on purpose: under heavy load the editor's 0.2 s animation
    /// has been seen to take more than 3 s, and the release normally comes
    /// as soon as the editor's scroll arrives or stops.
    internal static let jumpHoldLimit: Duration = .seconds(10)

    /// Keeps ``isJumping`` true until ``releaseJumpHold(_:)`` is called with
    /// the returned id, or ``jumpHoldLimit`` passes.
    ///
    /// `jumpSettleWindow` assumes the editor's animated scroll finishes in
    /// about `jumpAnimationDuration`. On a busy machine its frames can arrive
    /// much later. A frame that arrived after the window closed read as a
    /// fresh editor scroll, sent the Preview to that mid-animation line and
    /// left it there, about 70% down a long document, after a Go to Line 1
    /// (seen in `LargeMarkdownPreviewAppTests` under load). Holding the
    /// window open until the editor's animation completes ignores those
    /// frames. The Preview is already headed to the jump's own target.
    @discardableResult
    func holdJumpUntilEditorSettles() -> UUID {
        let id = UUID()
        jumpHold = (id, now() + Self.jumpHoldLimit)
        return id
    }

    /// Ends the hold that `id` names. A newer hold is left as it is.
    func releaseJumpHold(_ id: UUID) {
        guard jumpHold?.id == id else { return }
        jumpHold = nil
    }

    var acceptsInitialPosition: Bool {
        lastVisibleSourceLine == nil && pendingHeadingJump == nil && !isJumping
    }

    /// Until the new blocks arrive, only the source line is meaningful.
    /// A previous block's pixel offset cannot describe the new paragraph.
    /// Let the normal content-change path resolve the line on its own map.
    func retainEditorLineForNextLayout(_ line: Int) {
        guard line > 0, !isJumping, pendingHeadingJump == nil, targetSourceLine == nil else { return }
        lastVisibleSourceLine = line
        lastPreviewLocalOffset = nil
    }

    /// Use the restored editor only before either pane navigates. The map
    /// can arrive before the editor attaches (publish now) or after it
    /// (layout will resolve the retained line as usual).
    func restoreInitialEditorLine(_ line: Int) {
        guard line > 1, acceptsInitialPosition else { return }
        lastVisibleSourceLine = line
        reanchorPreviewAfterContentChange()
    }

    /// A reader who explicitly saved the first line is already at the
    /// destination. Retain that line across later saves, even when the
    /// hidden editor still has an older, nonzero pixel fallback.
    func restoreInitialPreviewLine(_ line: Int) {
        if line == 1, acceptsInitialPosition {
            lastVisibleSourceLine = 1
        } else {
            restoreInitialEditorLine(line)
        }
    }

    /// Switching between split and Preview alone changes the block heights.
    /// Keep the last accepted source anchor unless an explicit jump owns it.
    func previewWidthDidChange() {
        guard pendingHeadingJump == nil, !isJumping else { return }
        reanchorPreviewAfterContentChange()
    }

    /// Resolve against the newly committed source map, even when no child
    /// has reported a height yet. Paged layout can mount this block directly.
    internal func restoredPreviewTarget() -> PreviewBlockTarget? {
        guard let line = lastVisibleSourceLine, let target = blockTarget(forLine: line) else { return nil }
        guard let offset = lastPreviewLocalOffset else { return target }
        return PreviewBlockTarget(blockIndex: target.blockIndex, localProgress: 0, offsetWithinBlock: offset)
    }

    /// Restore Preview after its rendered blocks change. A new block ID can
    /// change SwiftUI's scroll geometry even when the source line count is
    /// unchanged; the editor's retained source line is the stable anchor.
    func reanchorPreviewAfterContentChange() {
        guard let target = restoredPreviewTarget() else { return }
        let blockIndex = target.blockIndex
        lastPreviewDrivenBlockIndex = nil
        lastEditorDrivenBlockIndex = blockIndex
        recordRequest(blockIndex, into: &recentEditorRequestedBlocks)
        animatesNextPreviewScroll = false
        targetPreviewBlock = target
        // A newly mounted Preview may not have measured any blocks yet. The
        // exact block target remains usable without a total-height fraction.
        let total = totalHeight
        targetPreviewFraction = total > 0
            ? (offsetUpTo(blockIndex: blockIndex) +
                (lastPreviewLocalOffset ?? height(for: blockIndex) * (targetPreviewBlock?.localProgress ?? 0))) / total
            : 0
    }

    /// The preview block containing `fraction` of the total document height,
    /// together with `fraction`'s own progress (0...1) through *that specific
    /// block* — what the preview should actually scroll to. Unlike
    /// `blockIndex(forPreviewFraction:)` alone plus a `.top`-anchored
    /// `scrollTo`, which always snaps the block's top edge to the viewport
    /// and so can never reveal the rest of a block taller than the viewport,
    /// pairing this with a proportional `scrollTo` anchor preserves the
    /// position *within* the block that `fraction` actually names.
    func blockIndexAndLocalProgress(forFraction fraction: Double) -> (blockIndex: Int, localProgress: Double)? {
        let total = totalHeight
        guard total > 0 else { return nil }
        let offset = fraction * total
        guard let blockIndex = blockIndex(forContentOffset: offset) else { return nil }
        let blockStart = offsetUpTo(blockIndex: blockIndex)
        let blockHeight = height(for: blockIndex)
        let localProgress = blockHeight > 0 ? (offset - blockStart) / blockHeight : 0
        return (blockIndex, min(max(localProgress, 0), 1))
    }

    /// The block to `scrollTo` for `fraction`, and the vertical anchor
    /// (0...1) to pair it with — what `TextualMarkdownPreview.scroll(to:)`
    /// hands straight to SwiftUI's `scrollTo(_:anchor:)`.
    ///
    /// `preciseBlock`, when the caller has one (``targetPreviewBlock``), is
    /// used in preference to deriving the block from `fraction` — see that
    /// property's doc comment for why the derivation
    /// (`blockIndexAndLocalProgress(forFraction:)`) is a lossy round trip
    /// that can resolve to the block *before* the intended one. `fraction`
    /// is still required as a fallback for callers with no precise block on
    /// hand.
    ///
    /// The anchor is `localProgress` only when the block overflows the
    /// viewport; otherwise it is 0 (`.top`). This is not a cosmetic choice:
    /// `scrollTo(_:anchor:)`'s resulting content offset is `blockTop +
    /// anchorY * (blockHeight - viewportHeight)`. For a block *shorter* than
    /// the viewport — most paragraphs, list items, headings — that second
    /// term is negative for any `anchorY > 0`, so the real offset lands
    /// *above* `blockTop`, spilling into the previous block. The next
    /// `previewContentOffsetDidChange` then reads that spillover back as an
    /// earlier block than the one actually requested, which defeats echo
    /// suppression (`isSuppressedEcho`) and drags the editor backward —
    /// surfaced as the scroll wheel "bouncing back" on ordinary,
    /// non-overflowing scroll-sync ticks. For a block that genuinely
    /// overflows, the same term is non-negative, so the offset never dips
    /// below `blockTop` and the round trip is exact — which is also the
    /// only case a proportional anchor is needed at all: a block that
    /// already fits in the viewport has nothing left to reveal.
    func previewScrollTarget(
        forFraction fraction: Double,
        viewportHeight: Double,
        preciseBlock: PreviewBlockTarget? = nil
    ) -> (blockIndex: Int, anchorY: Double)? {
        let resolved: (blockIndex: Int, localProgress: Double)
        if let preciseBlock {
            resolved = (preciseBlock.blockIndex, preciseBlock.localProgress)
        } else {
            guard let derived = blockIndexAndLocalProgress(forFraction: fraction) else { return nil }
            resolved = derived
        }
        let scrollableHeight = height(for: resolved.blockIndex) - viewportHeight
        guard scrollableHeight > 0 else { return (resolved.blockIndex, 0) }
        if let offsetWithinBlock = preciseBlock?.offsetWithinBlock {
            return (resolved.blockIndex, min(max(offsetWithinBlock / scrollableHeight, 0), 1))
        }
        return (resolved.blockIndex, resolved.localProgress)
    }
}

extension ScrollSyncController {
    private enum EagerJumpPosition {
        case unmeasured, atTarget, away
    }

    func shouldAnimateEagerJump(
        _ target: PreviewBlockTarget, measuredOffset: Double?,
        viewportHeight: Double, insets: (padding: Double, gap: Double)
    ) -> Bool {
        guard allBlockHeightsMeasured, let measuredOffset else { return true }
        return eagerJumpPosition(
            target, offset: measuredOffset, viewportHeight: viewportHeight, insets: insets
        ) != .atTarget
    }

    func missedEagerJump(
        _ target: PreviewBlockTarget, line: Int, offset: Double,
        viewportHeight: Double, insets: (padding: Double, gap: Double)
    ) -> Bool {
        guard lastVisibleSourceLine == line, blockTarget(forLine: line) == target,
              targetPreviewFraction == nil, targetPreviewBlock == nil, headingJumpID == nil
        else { return false }
        return eagerJumpPosition(target, offset: offset, viewportHeight: viewportHeight, insets: insets) == .away
    }

    /// In the unpaged stack all preceding blocks are measured. Scroll
    /// offsets can round and the anchor can include the top gap. Keep
    /// the full valid interval, clamped at the end of the document.
    private func eagerJumpPosition(
        _ target: PreviewBlockTarget, offset: Double,
        viewportHeight: Double, insets: (padding: Double, gap: Double)
    ) -> EagerJumpPosition {
        guard viewportHeight > 0, viewportHeight.isFinite, offset.isFinite, height(for: target.blockIndex) > 0,
              let anchor = previewScrollTarget(forFraction: 0, viewportHeight: viewportHeight, preciseBlock: target)
        else { return .unmeasured }
        let maximum = max(0, totalHeight + 2 * insets.padding - viewportHeight)
        let overflow = max(0, height(for: target.blockIndex) - viewportHeight)
        let start = insets.padding + offsetUpTo(blockIndex: target.blockIndex) + overflow * anchor.anchorY
        let minimum = target.blockIndex == 0 && anchor.anchorY == 0 ? 0 : min(start, maximum)
        return offset < minimum - 1 || offset > min(start + insets.gap, maximum) + 1 ? .away : .atTarget
    }
}
