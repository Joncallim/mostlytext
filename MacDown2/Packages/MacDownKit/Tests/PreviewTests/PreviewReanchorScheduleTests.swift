import Foundation
@testable import Preview
import Testing

@Suite("Preview reanchor ordering")
@MainActor
struct PreviewReanchorScheduleTests {
    @Test func explicitJumpRetiresLayoutRestore() throws {
        let blocks = [
            PreviewBlock(kind: .heading(level: 1), source: "# First", lineRange: 1 ... 1),
            PreviewBlock(kind: .paragraph, source: "tall", lineRange: 3 ... 10351),
            PreviewBlock(kind: .heading(level: 2), source: "## Last", lineRange: 10353 ... 10353),
        ]
        let controller = ScrollSyncController(
            map: ScrollSyncMap(blocks: blocks), blockHeights: [0: 43, 1: 165_638, 2: 40]
        )
        let layout = PreviewReanchorSchedule()
        let block = blocks[0].id
        #expect(!layout.begin(blockID: block))
        #expect(layout.measured(id: block, height: 43))
        let scheduled = layout.generation

        controller.queueHeadingJump(toLine: 10353, animated: true) { true }
        let jump = try #require(controller.consumeHeadingJump())
        let landing = PreviewEagerLanding()
        landing.begin(jump.block, line: 10353, replacing: layout)

        // The first motion can arrive after layout queued a restore.
        // Either callback would publish a second, immediate scroll.
        #expect(!layout.isCurrent(scheduled))
        if layout.geometryChanged() {
            controller.reanchorPreviewAfterContentChange()
        }
        #expect(!layout.measured(id: block, height: 44))
        #expect(controller.targetPreviewBlock == nil)
        #expect(controller.targetPreviewFraction == nil)
        #expect(landing.takeIfReady(offset: 33273.5, animating: true, movingFrom: 0) == nil)
        let check = try #require(landing.takeIfReady(offset: 33273.5, animating: false, deadlineReached: true))
        #expect(controller.missedEagerJump(
            check.target, line: check.line, offset: 33273.5, viewportHeight: 537, insets: (16, 8)
        ))

        #expect(!layout.begin(blockID: block))
        #expect(layout.geometryChanged())
        #expect(layout.measured(id: block, height: 44))
    }

    @Test func geometryResetBeforeTextualHeightKeepsMeasuredRetry() {
        let schedule = PreviewReanchorSchedule()
        let oldID = UUID()
        let currentID = UUID()
        let began = schedule.begin(blockID: currentID)
        let earlyAttempt = schedule.geometryChanged()
        let repeatedAttempt = schedule.geometryChanged()
        let staleMeasurement = schedule.measured(id: oldID, height: 42)
        let currentMeasurement = schedule.measured(id: currentID, height: 42)
        let afterCompletion = schedule.geometryChanged()
        #expect(!began)
        #expect(earlyAttempt)
        #expect(!repeatedAttempt)
        #expect(!staleMeasurement)
        #expect(currentMeasurement)
        #expect(!afterCompletion)
    }

    @Test func newerFrameRejectsPriorHeight() {
        let schedule = PreviewReanchorSchedule()
        let oldID = UUID()
        let currentID = UUID()
        let oldBegan = schedule.begin(blockID: oldID)
        let newBegan = schedule.begin(blockID: currentID)
        let staleMeasurement = schedule.measured(id: oldID, height: 42)
        let currentMeasurement = schedule.measured(id: currentID, height: 42)
        #expect(!oldBegan)
        #expect(!newBegan)
        #expect(!staleMeasurement)
        #expect(currentMeasurement)
    }

    @Test func tallBlockRetriesAsItsReportedHeightGrowsUntilTheFrameChanges() {
        let schedule = PreviewReanchorSchedule()
        let blockID = UUID()
        #expect(!schedule.begin(blockID: blockID))
        let firstToken = schedule.generation
        #expect(schedule.measured(id: blockID, height: 30))
        #expect(!schedule.measured(id: blockID, height: 30))
        #expect(schedule.measured(id: blockID, height: 400))
        #expect(schedule.viewportHeightDidChange(1200, localOffset: 500))
        #expect(schedule.measured(id: blockID, height: 950))
        #expect(schedule.measured(id: blockID, height: 1750))
        #expect(schedule.measured(id: blockID, height: 1800))
        #expect(!schedule.isCurrent(firstToken))

        #expect(!schedule.begin(blockID: blockID))
        #expect(schedule.measured(id: blockID, height: 950))
        let settledToken = schedule.generation
        #expect(schedule.viewportHeightDidChange(1200, localOffset: 500))
        #expect(!schedule.isCurrent(settledToken))
        #expect(schedule.measured(id: blockID, height: 1750))

        #expect(!schedule.begin(blockID: blockID))
        #expect(!schedule.isCurrent(firstToken))
        let secondToken = schedule.generation
        #expect(schedule.measured(id: blockID, height: 30))
        schedule.cancel()
        #expect(!schedule.isCurrent(secondToken))
        #expect(!schedule.measured(id: blockID, height: 950))
    }

    @Test func aProvisionalHeightAboveTheViewportStillRetriesWhenTextualGrows() {
        let schedule = PreviewReanchorSchedule()
        let blockID = UUID()
        #expect(!schedule.begin(blockID: blockID))
        #expect(schedule.measured(id: blockID, height: 1163.896))
        #expect(schedule.measured(id: blockID, height: 1563.896),
                "A first height that fits the viewport can still be provisional")
    }
}
