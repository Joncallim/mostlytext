import Foundation

@MainActor
public extension ScrollSyncController {
    /// Eager Preview has measured global heights, unlike paged Preview. Its
    /// geometry callback is already admitted only during a direct gesture;
    /// resolve that offset and bypass an earlier editor-to-Preview echo latch.
    func previewDirectContentOffsetDidChange(_ offset: Double) {
        guard let index = blockIndex(forContentOffset: offset) else { return }
        let measuredHeight = height(for: index)
        guard measuredHeight > 0 else { return }
        let localOffset = min(max(offset - offsetUpTo(blockIndex: index), 0), measuredHeight)
        previewVisibleBlockDidChange(index: index, offsetWithinBlock: localOffset)
    }

    /// Paged Preview reports an actually realized block at the viewport top.
    /// A global pixel offset cannot be inverted while preceding pages still
    /// have provisional heights.
    func previewVisibleBlockDidChange(index: Int, offsetWithinBlock: Double) {
        guard !isJumping, let entry = entry(forBlockIndex: index) else { return }
        let height = height(for: index)
        let progress = height > 0 ? min(max(offsetWithinBlock / height, 0), 1) : 0
        let offset = Int((Double(entry.lineRange.count) * progress).rounded(.down))
        let line = min(entry.lineRange.lowerBound + offset, entry.lineRange.upperBound)
        PreviewPagingProbe.shared.noteSync("preview block=\(index) line=\(line)")
        // The paged view calls this only during a direct Preview gesture.
        // A block-only editor echo latch would also suppress genuine reading
        // within the same tall block after an editor-driven jump.
        lastEditorDrivenBlockIndex = nil
        lastPreviewDrivenBlockIndex = index
        recordRequest(index, into: &recentPreviewRequestedBlocks)
        lastVisibleSourceLine = line
        lastPreviewLocalOffset = max(0, offsetWithinBlock)
        targetSourceLine = line
    }
}
