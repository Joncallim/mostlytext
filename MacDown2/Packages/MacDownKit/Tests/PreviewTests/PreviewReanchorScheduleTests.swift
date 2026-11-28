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
}
