import Foundation

/// Coalesces geometry callbacks emitted by eager preview blocks in one layout
/// pass. Keeping this reference type outside SwiftUI state means an individual
/// block measurement does not replace a dictionary-valued `@State` and redraw
/// the entire preview hierarchy.
@MainActor
final class PreviewHeightBatch {
    private struct EarlyMeasurement {
        let id: UUID
        let frameKey: PreviewBlockFrameKey?
        let index: Int
        let height: Double
    }

    private var heightsByID: [UUID: Double] = [:]
    private var idsByIndex: [Int: UUID] = [:]
    private var currentFrameKey: PreviewBlockFrameKey?
    private var hasReconciledFrame = false
    private var earlyMeasurements: [EarlyMeasurement] = []
    private var publishTask: Task<Void, Never>?

    deinit {
        publishTask?.cancel()
    }

    func record(_ height: Double, for blockIndex: Int, controller: ScrollSyncController) {
        let id = idsByIndex[blockIndex] ?? UUID()
        idsByIndex[blockIndex] = id
        record(height, for: id, at: blockIndex, controller: controller)
    }

    func record(
        _ height: Double, for id: UUID, at index: Int,
        frameKey: PreviewBlockFrameKey? = nil, controller: ScrollSyncController
    ) {
        // A removed view can report geometry after the next parsed frame has
        // reconciled this index. Its old ID must not replace the new owner's
        // measurement or trigger a stale reanchor.
        if hasReconciledFrame {
            guard currentFrameKey == frameKey else {
                // A new child's first geometry can precede the parent's
                // onChange, even when it retains the old block ID. Stage it
                // under its frame key; reconciliation admits only the new
                // owner's measurement.
                stageEarlyMeasurement(height, for: id, at: index, frameKey: frameKey)
                return
            }
            guard idsByIndex[index] == id else {
                // A new child's first geometry may precede the parent's
                // block-list onChange. Hold it by ID, without publishing it
                // into the old index; reconcile admits it only if that ID
                // actually belongs to the incoming frame at this index.
                stageEarlyMeasurement(height, for: id, at: index, frameKey: frameKey)
                return
            }
        } else if let currentID = idsByIndex[index], currentID != id {
            return
        }
        guard heightsByID[id] != height else { return }
        idsByIndex[index] = id
        heightsByID[id] = height
        schedulePublish(to: controller)
    }

    func measuredHeight(for id: UUID) -> Double {
        heightsByID[id] ?? 0
    }

    func hasMeasuredPositiveHeight(for id: UUID) -> Bool {
        measuredHeight(for: id) > 0
    }

    func reconcile(
        with blocks: [PreviewBlock], frameKey: PreviewBlockFrameKey? = nil,
        controller: ScrollSyncController
    ) {
        hasReconciledFrame = true
        currentFrameKey = frameKey
        let validIDs = Set(blocks.map(\.id))
        heightsByID = heightsByID.filter { validIDs.contains($0.key) }
        idsByIndex = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($0.offset, $0.element.id) })
        for measurement in earlyMeasurements
            where measurement.frameKey == frameKey && idsByIndex[measurement.index] == measurement.id {
            heightsByID[measurement.id] = measurement.height
        }
        earlyMeasurements.removeAll(keepingCapacity: true)
        flush(to: controller)
    }

    func retainEntries(before count: Int, controller: ScrollSyncController) {
        let retainedIDs = Set(idsByIndex.filter { $0.key < count }.map(\.value))
        heightsByID = heightsByID.filter { retainedIDs.contains($0.key) }
        idsByIndex = idsByIndex.filter { $0.key < count }
        earlyMeasurements = earlyMeasurements.filter { $0.index < count }
        flush(to: controller)
    }

    func flush(to controller: ScrollSyncController) {
        publishTask?.cancel()
        publishTask = nil
        controller.update(blockHeights: currentHeights)
    }

    private func schedulePublish(to controller: ScrollSyncController) {
        guard publishTask == nil else { return }
        publishTask = Task { @MainActor [weak self, weak controller] in
            // Let all `onGeometryChange` callbacks in the current turn join
            // the same immutable snapshot before publishing it once.
            await Task.yield()
            guard !Task.isCancelled, let self, let controller else { return }
            publishTask = nil
            controller.update(blockHeights: currentHeights)
        }
    }

    private func stageEarlyMeasurement(
        _ height: Double, for id: UUID, at index: Int, frameKey: PreviewBlockFrameKey?
    ) {
        earlyMeasurements.removeAll { $0.id == id && $0.frameKey == frameKey && $0.index == index }
        earlyMeasurements.append(EarlyMeasurement(id: id, frameKey: frameKey, index: index, height: height))
    }

    private var currentHeights: [Int: Double] {
        idsByIndex.reduce(into: [Int: Double]()) { result, item in
            if let height = heightsByID[item.value] {
                result[item.key] = height
            }
        }
    }
}
