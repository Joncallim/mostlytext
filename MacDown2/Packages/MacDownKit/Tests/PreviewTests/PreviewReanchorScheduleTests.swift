import Foundation
@testable import Preview
import Testing

@Suite("Preview reanchor ordering")
@MainActor
struct PreviewReanchorScheduleTests {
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
