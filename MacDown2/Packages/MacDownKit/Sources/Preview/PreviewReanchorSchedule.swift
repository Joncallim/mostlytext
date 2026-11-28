import Foundation

/// Keeps a measured-block retry after an early layout offset reset. Textual
/// can publish its block height after SwiftUI has already reset the scroller.
struct PreviewReanchorSchedule {
    private var pendingBlockID: UUID?
    private var attemptedGeometry = false

    mutating func begin(blockID: UUID?) -> Bool {
        pendingBlockID = blockID
        attemptedGeometry = false
        return blockID == nil
    }

    mutating func geometryChanged() -> Bool {
        guard pendingBlockID != nil, !attemptedGeometry else { return false }
        attemptedGeometry = true
        return true
    }

    mutating func measured(id: UUID, height: CGFloat) -> Bool {
        guard pendingBlockID == id, height > 0 else { return false }
        pendingBlockID = nil
        return true
    }
}
