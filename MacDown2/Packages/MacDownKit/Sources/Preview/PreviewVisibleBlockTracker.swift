import Foundation

/// Actual viewport geometry is the only authority for Preview -> Editor
/// scrolling in paged mode. Offscreen page estimates never enter this index.
@MainActor
final class PreviewVisibleBlockTracker {
    /// Measured in the scroll content, including the top padding. A clip
    /// scroll must not require every mounted child to move and report again.
    struct Frame: Equatable {
        let index: Int
        let minY: Double
        let height: Double
        var topGap: Double = 0
    }

    private var frameKey: PreviewBlockFrameKey?
    private(set) var viewportHeight: Double = 0
    private(set) var scrollOffset: Double = 0
    private var validIDs: Set<UUID> = []
    private var frames: [UUID: Frame] = [:]

    func beginFrame(_ key: PreviewBlockFrameKey, blocks: [PreviewBlock], layoutOffset: Double = 0) {
        frameKey = key
        // Only the spacer layout may reuse a stationary scroll offset. Reverse
        // sync always needs fresh block frames and a new direct gesture.
        scrollOffset = layoutOffset
        validIDs = Set(blocks.map(\.id))
        frames.removeAll(keepingCapacity: true)
    }

    func recordViewportOffset(_ offset: Double, frameKey key: PreviewBlockFrameKey) {
        guard frameKey == key else { return }
        scrollOffset = offset
    }

    func setViewportHeight(_ height: Double) {
        viewportHeight = max(0, height)
    }

    func record(_ frame: Frame, for id: UUID, frameKey key: PreviewBlockFrameKey) {
        guard frameKey == key, validIDs.contains(id) else { return }
        guard frame.height > 0, frame.height.isFinite, frame.minY.isFinite else {
            frames.removeValue(forKey: id)
            return
        }
        frames[id] = frame
    }

    func hasFrame(for id: UUID, frameKey key: PreviewBlockFrameKey) -> Bool {
        frameKey == key && frames[id] != nil
    }

    func intersectsViewport(for id: UUID, frameKey key: PreviewBlockFrameKey) -> Bool {
        guard frameKey == key, viewportHeight > 0, let frame = frames[id] else { return false }
        return frame.minY + frame.topGap < scrollOffset + viewportHeight && frame.minY + frame.height > scrollOffset
    }

    func pageDidDisappear(_ range: Range<Int>, frameKey key: PreviewBlockFrameKey) {
        guard frameKey == key else { return }
        frames = frames.filter { !range.contains($0.value.index) }
    }

    func contentOrigin(for id: UUID, frameKey key: PreviewBlockFrameKey) -> Double? {
        frameKey == key ? frames[id]?.minY : nil
    }

    /// A frame crossing the viewport top is exact. When top padding is visible,
    /// use the nearest rendered block below it, never a missing offscreen one.
    func topVisibleBlock(frameKey key: PreviewBlockFrameKey, viewportHeight: Double) -> (index: Int, offset: Double)? {
        guard frameKey == key, viewportHeight > 0 else { return nil }
        let crossing = frames.values.filter { $0.minY <= scrollOffset && $0.minY + $0.height > scrollOffset }
            .max { $0.minY < $1.minY }
        if let crossing {
            return (crossing.index, max(0, scrollOffset - crossing.minY))
        }
        guard let below = frames.values.filter({ $0.minY >= scrollOffset && $0.minY < scrollOffset + viewportHeight })
            .min(by: { $0.minY < $1.minY }) else {
            return nil
        }
        return (below.index, 0)
    }
}
