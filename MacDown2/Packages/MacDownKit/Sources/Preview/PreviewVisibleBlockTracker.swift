import Foundation

/// Actual viewport geometry is the only authority for Preview -> Editor
/// scrolling in paged mode. Offscreen page estimates never enter this index.
@MainActor
final class PreviewVisibleBlockTracker {
    struct Frame: Equatable {
        let index: Int
        let minY: Double
        let height: Double
    }

    private var sourceIdentity: String?
    private var viewportHeight: Double = 0
    private var validIDs: Set<UUID> = []
    private var frames: [UUID: Frame] = [:]

    func beginFrame(_ identity: String, blocks: [PreviewBlock]) {
        sourceIdentity = identity
        validIDs = Set(blocks.map(\.id))
        frames.removeAll(keepingCapacity: true)
    }

    func setViewportHeight(_ height: Double) {
        viewportHeight = max(0, height)
        if viewportHeight > 0 {
            frames = frames.filter { isNearViewport($0.value) }
        }
    }

    func record(_ frame: Frame, for id: UUID, sourceIdentity identity: String) {
        guard sourceIdentity == identity, validIDs.contains(id), frame.height > 0 else { return }
        guard isNearViewport(frame) else {
            frames.removeValue(forKey: id)
            return
        }
        frames[id] = frame
    }

    func hasFrame(for id: UUID, sourceIdentity identity: String) -> Bool {
        sourceIdentity == identity && frames[id] != nil
    }

    func pageDidDisappear(_ range: Range<Int>, sourceIdentity identity: String) {
        guard sourceIdentity == identity else { return }
        frames = frames.filter { !range.contains($0.value.index) }
    }

    private func isNearViewport(_ frame: Frame) -> Bool {
        guard viewportHeight > 0 else { return true }
        return frame.minY < viewportHeight * 2 && frame.minY + frame.height > -viewportHeight * 2
    }

    /// A frame crossing the viewport top is exact. When top padding is visible,
    /// use the nearest rendered block below it, never a missing offscreen one.
    func topVisibleBlock(sourceIdentity identity: String, viewportHeight: Double) -> (index: Int, offset: Double)? {
        guard sourceIdentity == identity, viewportHeight > 0 else { return nil }
        let crossing = frames.values.filter { $0.minY <= 0 && $0.minY + $0.height > 0 }
            .max { $0.minY < $1.minY }
        if let crossing {
            return (crossing.index, max(0, -crossing.minY))
        }
        guard let below = frames.values.filter({ $0.minY >= 0 && $0.minY < viewportHeight })
            .min(by: { $0.minY < $1.minY }) else {
            return nil
        }
        return (below.index, 0)
    }
}
