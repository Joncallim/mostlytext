import Foundation
@testable import Preview
import Testing

@Suite("Preview height batching")
@MainActor
struct PreviewHeightBatchTests {
    @Test func retiredSameIDGeometryCannotOverwriteNewFrameHeight() {
        let block = PreviewBlock(kind: .paragraph, source: "unchanged", lineRange: 1 ... 1)
        let controller = ScrollSyncController()
        let batch = PreviewHeightBatch()
        let first = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let replacement = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        batch.reconcile(with: [block], frameKey: first, controller: controller)
        batch.record(100, for: block.id, at: 0, frameKey: first, controller: controller)
        batch.flush(to: controller)
        #expect(controller.blockHeights == [0: 100])

        // A new contribution frame can retain an unchanged block ID. A late
        // zero-height callback from its retired view must not clear the new
        // frame's scroll geometry.
        batch.reconcile(with: [block], frameKey: replacement, controller: controller)
        batch.record(0, for: block.id, at: 0, frameKey: first, controller: controller)
        batch.flush(to: controller)
        #expect(controller.blockHeights == [0: 100])
        batch.record(110, for: block.id, at: 0, frameKey: replacement, controller: controller)
        batch.flush(to: controller)
        #expect(controller.blockHeights == [0: 110])
    }

    @Test func newSameIDGeometryBeforeParentReconcileIsRetained() {
        let block = PreviewBlock(kind: .paragraph, source: "unchanged", lineRange: 1 ... 1)
        let controller = ScrollSyncController()
        let batch = PreviewHeightBatch()
        let first = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let replacement = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        batch.reconcile(with: [block], frameKey: first, controller: controller)
        batch.record(100, for: block.id, at: 0, frameKey: first, controller: controller)
        batch.flush(to: controller)

        batch.record(120, for: block.id, at: 0, frameKey: replacement, controller: controller)
        #expect(controller.blockHeights == [0: 100])
        batch.record(105, for: block.id, at: 0, frameKey: first, controller: controller)
        batch.reconcile(with: [block], frameKey: replacement, controller: controller)
        #expect(controller.blockHeights == [0: 120])
    }

    @Test func publishesOneLatestSnapshotForManyGeometryCallbacks() {
        let controller = ScrollSyncController()
        let batch = PreviewHeightBatch()

        batch.record(10, for: 0, controller: controller)
        batch.record(20, for: 1, controller: controller)
        batch.record(12, for: 0, controller: controller)

        // No mutable SwiftUI state is replaced for each callback. The view
        // publishes the accumulated immutable snapshot at its batch boundary.
        #expect(controller.blockHeights.isEmpty)
        batch.flush(to: controller)
        #expect(controller.blockHeights == [0: 12, 1: 20])
    }

    @Test func retainingBlocksDropsOnlyTheRemovedTail() {
        let controller = ScrollSyncController()
        let batch = PreviewHeightBatch()
        batch.record(10, for: 0, controller: controller)
        batch.record(20, for: 1, controller: controller)
        batch.record(30, for: 2, controller: controller)
        batch.flush(to: controller)

        batch.retainEntries(before: 2, controller: controller)

        #expect(controller.blockHeights == [0: 10, 1: 20])
    }

    @Test func reconcilesMeasuredHeightsByStableBlockIdentity() {
        let firstID = UUID()
        let secondID = UUID()
        let first = PreviewBlock(id: firstID, kind: .paragraph, source: "first", lineRange: 1 ... 1)
        let second = PreviewBlock(id: secondID, kind: .paragraph, source: "second", lineRange: 3 ... 3)
        let controller = ScrollSyncController()
        let batch = PreviewHeightBatch()

        batch.record(10, for: firstID, at: 0, controller: controller)
        batch.record(20, for: secondID, at: 1, controller: controller)
        batch.flush(to: controller)
        batch.reconcile(with: [second, first], controller: controller)

        #expect(controller.blockHeights == [0: 20, 1: 10])
    }

    @Test func retiredBlockCannotPublishHeightAfterReplacement() {
        let oldID = UUID()
        let newID = UUID()
        let replacement = PreviewBlock(id: newID, kind: .paragraph, source: "new", lineRange: 1 ... 1)
        let controller = ScrollSyncController()
        let batch = PreviewHeightBatch()

        batch.record(10, for: oldID, at: 0, controller: controller)
        batch.reconcile(with: [replacement], controller: controller)
        batch.record(20, for: newID, at: 0, controller: controller)
        batch.record(99, for: oldID, at: 0, controller: controller)
        batch.record(88, for: oldID, at: 1, controller: controller)
        batch.flush(to: controller)

        #expect(controller.blockHeights == [0: 20])
        batch.reconcile(with: [replacement], controller: controller)
        #expect(controller.blockHeights == [0: 20])
    }

    @Test func newHeightPublishesBeforeMeasuredBlockReanchor() {
        let heading = PreviewBlock(kind: .heading(level: 1), source: "# Top", lineRange: 1 ... 1)
        let old = PreviewBlock(kind: .paragraph, source: "old", lineRange: 3 ... 3)
        let replacement = PreviewBlock(kind: .paragraph, source: "new", lineRange: 3 ... 3)
        let controller = ScrollSyncController(map: ScrollSyncMap(blocks: [heading, old]))
        let batch = PreviewHeightBatch()
        let schedule = PreviewReanchorSchedule()
        batch.reconcile(with: [heading, old], controller: controller)
        batch.record(10, for: heading.id, at: 0, controller: controller)
        batch.record(100, for: old.id, at: 1, controller: controller)
        batch.flush(to: controller)
        controller.editorDidScroll(toLine: 3)

        batch.reconcile(with: [heading, replacement], controller: controller)
        controller.update(map: ScrollSyncMap(blocks: [heading, replacement]))
        let needsMeasurement = !schedule.begin(blockID: replacement.id)
        batch.record(1000, for: replacement.id, at: 1, controller: controller)
        let measured = schedule.measured(id: replacement.id, height: 1000)
        if measured {
            batch.flush(to: controller)
            controller.reanchorPreviewAfterContentChange()
        }

        #expect(needsMeasurement && measured)
        #expect(controller.blockHeights[1] == 1000)
        #expect(controller.targetPreviewBlock?.blockIndex == 1)
        #expect(controller.targetPreviewFraction == 10.0 / 1010.0)
    }

    @Test func newChildMeasurementBeforeParentReconcileIsRetained() {
        let old = PreviewBlock(kind: .paragraph, source: "old", lineRange: 1 ... 1)
        let replacement = PreviewBlock(kind: .paragraph, source: "new", lineRange: 1 ... 1)
        let controller = ScrollSyncController(map: ScrollSyncMap(blocks: [old]))
        let batch = PreviewHeightBatch()
        let firstFrame = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let replacementFrame = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        batch.reconcile(with: [old], frameKey: firstFrame, controller: controller)
        batch.record(10, for: old.id, at: 0, frameKey: firstFrame, controller: controller)
        batch.flush(to: controller)

        batch.record(20, for: replacement.id, at: 0, frameKey: replacementFrame, controller: controller)
        #expect(controller.blockHeights == [0: 10], "The new child cannot steal the old frame")
        batch.reconcile(with: [replacement], frameKey: replacementFrame, controller: controller)
        #expect(controller.blockHeights == [0: 20], "The matching early measurement must survive reconciliation")
    }

    @Test func farTallBlockNeedsPublishedHeightBeforeSecondPagedScroll() {
        let heading = PreviewBlock(kind: .heading(level: 1), source: "# Far", lineRange: 1 ... 1)
        let tall = PreviewBlock(kind: .paragraph, source: "tall", lineRange: 3 ... 80)
        let controller = ScrollSyncController(map: ScrollSyncMap(blocks: [heading, tall]))
        let batch = PreviewHeightBatch()
        batch.reconcile(with: [heading, tall], controller: controller)
        let target = PreviewBlockTarget(blockIndex: 1, localProgress: 0, offsetWithinBlock: 500)
        batch.record(1000, for: tall.id, at: 1, controller: controller)
        #expect(controller.previewScrollTarget(
            forFraction: 0, viewportHeight: 350, preciseBlock: target
        )?.anchorY == 0)

        // `renderedBlock` must flush before publishing `pagedReadyTarget`.
        batch.flush(to: controller)
        let ready = controller.previewScrollTarget(forFraction: 0, viewportHeight: 350, preciseBlock: target)
        #expect(ready?.blockIndex == 1)
        #expect(abs((ready?.anchorY ?? 0) - (500.0 / 650.0)) < 0.0001)
    }
}
