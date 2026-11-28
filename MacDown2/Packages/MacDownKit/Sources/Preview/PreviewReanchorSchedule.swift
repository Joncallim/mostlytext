import Foundation

/// Keeps a measured-block retry after an early layout offset reset. Textual
/// can publish its block height after SwiftUI has already reset the scroller.
@MainActor
final class PreviewReanchorSchedule {
    private(set) var generation: UInt64 = 0
    private var frameBlockID: UUID?
    private var pendingBlockID: UUID?
    private var attemptedGeometry = false
    private var lastMeasuredHeight: CGFloat?
    private var requiredHeight: CGFloat?

    func begin(blockID: UUID?, requiredHeight: CGFloat? = nil) -> Bool {
        generation &+= 1
        frameBlockID = blockID
        pendingBlockID = blockID
        attemptedGeometry = false
        lastMeasuredHeight = nil
        self.requiredHeight = requiredHeight
        return blockID == nil
    }

    func cancel() {
        generation &+= 1
        frameBlockID = nil
        pendingBlockID = nil
    }

    func isCurrent(_ token: UInt64) -> Bool {
        token == generation
    }

    func viewportHeightDidChange(_ height: CGFloat, localOffset: Double) -> Bool {
        guard let frameBlockID, localOffset > 0 else { return false }
        generation &+= 1
        let updatedRequirement = CGFloat(localOffset) + height
        requiredHeight = updatedRequirement
        if let lastMeasuredHeight {
            pendingBlockID = lastMeasuredHeight < updatedRequirement ? frameBlockID : nil
        }
        return lastMeasuredHeight != nil
    }

    func geometryChanged() -> Bool {
        guard pendingBlockID != nil, !attemptedGeometry else { return false }
        attemptedGeometry = true
        return true
    }

    func measured(id: UUID, height: CGFloat) -> Bool {
        guard pendingBlockID == id, height > 0, height != lastMeasuredHeight else { return false }
        lastMeasuredHeight = height
        // Textual can report a short first layout and grow the same block
        // later. Keep restoring its within-block reading position as it grows;
        // a direct gesture cancels this frame's pending restoration.
        if requiredHeight.map({ height >= $0 }) ?? true {
            pendingBlockID = nil
        }
        return true
    }
}
