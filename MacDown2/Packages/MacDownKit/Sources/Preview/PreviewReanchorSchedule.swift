import Foundation

/// Keeps a measured-block retry after an early layout offset reset. Textual
/// can publish its block height after SwiftUI has already reset the scroller.
@MainActor
final class PreviewReanchorSchedule {
    private var pendingBlockID: UUID?
    private var attemptedGeometry = false

    func begin(blockID: UUID?) -> Bool {
        pendingBlockID = blockID
        attemptedGeometry = false
        return blockID == nil
    }

    func geometryChanged() -> Bool {
        guard pendingBlockID != nil, !attemptedGeometry else { return false }
        attemptedGeometry = true
        return true
    }

    func measured(id: UUID, height: CGFloat) -> Bool {
        guard pendingBlockID == id, height > 0 else { return false }
        pendingBlockID = nil
        return true
    }
}
