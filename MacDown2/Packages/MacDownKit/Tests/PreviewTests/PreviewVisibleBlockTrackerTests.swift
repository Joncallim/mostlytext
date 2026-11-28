@testable import Preview
import Testing

@MainActor
struct PreviewVisibleBlockTrackerTests {
    @Test func actualFramesWinAndStalePageFramesAreDropped() {
        let first = PreviewBlock(kind: .paragraph, source: "first", lineRange: 1 ... 2)
        let second = PreviewBlock(kind: .paragraph, source: "second", lineRange: 3 ... 4)
        let tracker = PreviewVisibleBlockTracker()
        tracker.beginFrame("revision-1", blocks: [first, second])
        tracker.record(.init(index: 0, minY: -30, height: 100), for: first.id, sourceIdentity: "revision-1")
        tracker.record(.init(index: 1, minY: 70, height: 100), for: second.id, sourceIdentity: "revision-1")
        #expect(tracker.topVisibleBlock(sourceIdentity: "revision-1")?.index == 0)
        #expect(tracker.topVisibleBlock(sourceIdentity: "revision-1")?.offset == 30)
        tracker.pageDidDisappear(0 ..< 1, sourceIdentity: "revision-1")
        #expect(tracker.topVisibleBlock(sourceIdentity: "revision-1")?.index == 1)
        tracker.beginFrame("revision-2", blocks: [second])
        tracker.record(.init(index: 0, minY: -1, height: 100), for: first.id, sourceIdentity: "revision-1")
        #expect(tracker.topVisibleBlock(sourceIdentity: "revision-2")?.index == nil)
    }

    @Test func pagedControllerUsesRealBlockAndWithinBlockLines() {
        let map = ScrollSyncMap(entries: [
            .init(lineRange: 1 ... 2, blockIndex: 0),
            .init(lineRange: 10 ... 19, blockIndex: 1),
        ])
        let controller = ScrollSyncController(map: map, blockHeights: [1: 100])
        controller.previewVisibleBlockDidChange(index: 1, offsetWithinBlock: 55)
        #expect(controller.targetSourceLine == 15)
        controller.targetSourceLine = nil
        controller.previewVisibleBlockDidChange(index: 0, offsetWithinBlock: 0)
        #expect(controller.targetSourceLine == 1)
    }
}
