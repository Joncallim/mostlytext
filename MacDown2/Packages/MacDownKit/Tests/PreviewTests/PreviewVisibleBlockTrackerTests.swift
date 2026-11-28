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
        #expect(tracker.topVisibleBlock(sourceIdentity: "revision-1", viewportHeight: 100)?.index == 0)
        #expect(tracker.topVisibleBlock(sourceIdentity: "revision-1", viewportHeight: 100)?.offset == 30)
        tracker.pageDidDisappear(0 ..< 1, sourceIdentity: "revision-1")
        #expect(tracker.topVisibleBlock(sourceIdentity: "revision-1", viewportHeight: 100)?.index == 1)
        tracker.beginFrame("revision-2", blocks: [second])
        tracker.record(.init(index: 0, minY: -1, height: 100), for: first.id, sourceIdentity: "revision-1")
        #expect(tracker.topVisibleBlock(sourceIdentity: "revision-2", viewportHeight: 100)?.index == nil)
    }

    @Test func offscreenRetainedFrameCannotDriveEditor() {
        let block = PreviewBlock(kind: .paragraph, source: "below", lineRange: 5 ... 6)
        let tracker = PreviewVisibleBlockTracker()
        tracker.beginFrame("frame", blocks: [block])
        tracker.record(.init(index: 0, minY: 550, height: 40), for: block.id, sourceIdentity: "frame")
        #expect(tracker.topVisibleBlock(sourceIdentity: "frame", viewportHeight: 350)?.index == nil)
        tracker.record(.init(index: 0, minY: 340, height: 40), for: block.id, sourceIdentity: "frame")
        #expect(tracker.topVisibleBlock(sourceIdentity: "frame", viewportHeight: 350)?.index == 0)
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

    @Test func directEagerScrollWithinEditorJumpedTallBlockRetainsPixelProgress() {
        let map = ScrollSyncMap(entries: [.init(lineRange: 1 ... 20, blockIndex: 0)])
        let controller = ScrollSyncController(map: map, blockHeights: [0: 1000])
        controller.editorDidScroll(toLine: 2)
        controller.targetPreviewFraction = nil
        controller.targetPreviewBlock = nil

        controller.previewContentOffsetDidChange(500)
        #expect(controller.targetSourceLine == nil, "The echo handler suppresses this same-block gesture")
        controller.previewDirectContentOffsetDidChange(500)
        let echoedLine = controller.targetSourceLine
        #expect(echoedLine == 11)
        #expect(controller.lastPreviewLocalOffset == 500)
        controller.targetSourceLine = nil
        controller.editorDidScroll(toLine: 11)
        controller.reanchorPreviewAfterContentChange()
        #expect(controller.targetPreviewBlock?.offsetWithinBlock == 500)
    }

    @Test func eagerDirectScrollDoesNotInventProgressForUnmeasuredBlock() {
        let map = ScrollSyncMap(entries: [
            .init(lineRange: 1 ... 2, blockIndex: 0),
            .init(lineRange: 3 ... 20, blockIndex: 1),
        ])
        let controller = ScrollSyncController(map: map, blockHeights: [0: 100])
        controller.previewDirectContentOffsetDidChange(500)
        #expect(controller.targetSourceLine == nil)
        #expect(controller.lastPreviewLocalOffset == nil)
    }

    @Test func directPreviewGestureWithinEditorJumpedTallBlockReplacesEchoLatch() {
        let map = ScrollSyncMap(entries: [.init(lineRange: 1 ... 20, blockIndex: 0)])
        let controller = ScrollSyncController(map: map, blockHeights: [0: 1000])
        controller.editorDidScroll(toLine: 2)
        controller.targetPreviewFraction = nil
        controller.targetPreviewBlock = nil

        // The view admits this callback only while a direct Preview gesture
        // owns geometry. Staying in the same block is still a real scroll.
        controller.previewVisibleBlockDidChange(index: 0, offsetWithinBlock: 500)
        #expect(controller.targetSourceLine == 11)
        #expect(controller.lastPreviewLocalOffset == 500)
        controller.targetSourceLine = nil
        controller.reanchorPreviewAfterContentChange()
        #expect(controller.targetPreviewBlock?.blockIndex == 0)
    }
}
