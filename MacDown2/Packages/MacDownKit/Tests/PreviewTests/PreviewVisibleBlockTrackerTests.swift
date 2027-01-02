import Foundation
@testable import Preview
import Testing

@MainActor
struct PreviewVisibleBlockTrackerTests {
    @Test func oldContributionFrameCannotRestoreGeometryWhenSourceIsUnchanged() {
        let block = PreviewBlock(kind: .paragraph, source: "unchanged", lineRange: 1 ... 2)
        let tracker = PreviewVisibleBlockTracker()
        let first = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let replacement = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        tracker.beginFrame(first, blocks: [block])
        tracker.record(.init(index: 0, minY: -70, height: 100), for: block.id, frameKey: first)
        #expect(tracker.topVisibleBlock(frameKey: first, viewportHeight: 100)?.offset == 70)

        // An image/math contribution can replace the displayed frame without
        // changing the parsed Markdown source or this unaffected block's ID.
        tracker.beginFrame(replacement, blocks: [block])
        tracker.record(.init(index: 0, minY: -70, height: 100), for: block.id, frameKey: first)
        #expect(tracker.topVisibleBlock(frameKey: replacement, viewportHeight: 100) == nil)
        tracker.record(.init(index: 0, minY: -15, height: 100), for: block.id, frameKey: replacement)
        #expect(tracker.topVisibleBlock(frameKey: replacement, viewportHeight: 100)?.offset == 15)
    }

    @Test func retiredFrameCannotRemountItsFarViewportAfterReplacement() {
        let tracker = PreviewVisibleBlockTracker()
        let first = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let next = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        tracker.beginFrame(first, blocks: [])
        tracker.recordViewportOffset(40000, frameKey: first)
        #expect(tracker.scrollOffset == 40000)
        #expect(tracker.measuredOffset(for: first) == 40000)

        tracker.beginFrame(next, blocks: [])
        tracker.recordViewportOffset(40000, frameKey: first)
        #expect(tracker.scrollOffset == 0)
        #expect(tracker.measuredOffset(for: next) == nil)
        tracker.recordViewportOffset(0, frameKey: next)
        #expect(tracker.measuredOffset(for: next) == 0)
        #expect(tracker.measuredOffset(for: first) == nil)
        tracker.recordViewportOffset(800, frameKey: next)
        #expect(tracker.scrollOffset == 800)
    }

    @Test func eagerJumpRequiresFreshOffsetAfterAReparse() {
        let tracker = PreviewVisibleBlockTracker()
        let first = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let next = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let block = PreviewBlock(kind: .paragraph, source: "first", lineRange: 1 ... 1)
        let controller = ScrollSyncController(map: ScrollSyncMap(blocks: [block]), blockHeights: [0: 40000])
        let target = PreviewBlockTarget(blockIndex: 0, localProgress: 0)
        func needsMotion() -> Bool {
            controller.shouldAnimateEagerJump(
                target, measuredOffset: tracker.measuredOffset(for: next), viewportHeight: 600, insets: (16, 0)
            )
        }

        tracker.beginFrame(first, blocks: [block])
        tracker.recordViewportOffset(3805, frameKey: first)
        tracker.beginFrame(next, blocks: [block])
        tracker.recordViewportOffset(0, frameKey: first)
        #expect(needsMotion())
        tracker.recordViewportOffset(0, frameKey: next)
        #expect(!needsMotion())
    }

    @Test func stationaryLayoutRetiresOldFramesAndZeroHeightTargets() {
        let tracker = PreviewVisibleBlockTracker()
        let block = PreviewBlock(kind: .paragraph, source: "body", lineRange: 40000 ... 40000)
        let old = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let new = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let frame = PreviewVisibleBlockTracker.Frame(index: 0, minY: 600_010, height: 50)
        tracker.setViewportHeight(600)
        tracker.beginFrame(old, blocks: [block])
        tracker.record(frame, for: block.id, frameKey: old)
        tracker.beginFrame(new, blocks: [block], layoutOffset: 600_000)
        tracker.recordViewportOffset(0, frameKey: old)
        #expect(tracker.scrollOffset == 600_000)
        #expect(tracker.measuredOffset(for: new) == nil)
        #expect(!tracker.intersectsViewport(for: block.id, frameKey: new))
        tracker.record(frame, for: block.id, frameKey: new)
        #expect(tracker.intersectsViewport(for: block.id, frameKey: new))
        tracker.record(.init(index: 0, minY: 600_010, height: 0), for: block.id, frameKey: new)
        #expect(!tracker.intersectsViewport(for: block.id, frameKey: new))
        tracker.record(frame, for: block.id, frameKey: new)
        #expect(tracker.intersectsViewport(for: block.id, frameKey: new))
    }

    @Test func explicitShortJumpRequiresAlignmentUnlessTheDocumentEnds() {
        let block = PreviewBlock(kind: .paragraph, source: "Body", lineRange: 39999 ... 39999)
        let last = PreviewBlock(kind: .paragraph, source: "Final", lineRange: 49921 ... 49921)
        let tracker = PreviewVisibleBlockTracker()
        let key = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        tracker.beginFrame(key, blocks: [block, last])
        tracker.setViewportHeight(537)
        tracker.recordViewportOffset(605_589, frameKey: key)
        func accepts(_ top: Double, height: Double = 20, animated: Bool = true) -> Bool {
            let request = PreviewPagedNavigation(
                id: UUID(), blockID: block.id, target: .init(blockIndex: 0, localProgress: 0),
                frameKey: key, animated: animated
            )
            tracker.record(.init(index: 0, minY: tracker.scrollOffset + top - 8, height: height + 8, topGap: 8),
                           for: block.id, frameKey: key)
            let measured = tracker.acceptsLanding(request, lastBlockID: last.id, padding: 16)
            var correcting = request
            correcting.landing = .correcting
            #expect(tracker.acceptsLanding(correcting, lastBlockID: last.id, padding: 16) == measured)
            return measured
        }
        #expect(!accepts(536))
        #expect(!accepts(350))
        #expect(!accepts(-12))
        #expect(accepts(0))
        #expect(accepts(8))
        #expect(accepts(350, animated: false))
        #expect(accepts(-200, height: 900))
        tracker.record(.init(index: 1, minY: 100, height: 20), for: last.id, frameKey: key)
        #expect(!accepts(350))
        tracker.record(.init(index: 1, minY: 606_050, height: 20), for: last.id, frameKey: key)
        #expect(!accepts(350))
        tracker.record(.init(index: 1, minY: 606_090, height: 20), for: last.id, frameKey: key)
        #expect(accepts(350))
        #expect(!accepts(-12))
        #expect(!accepts(540))
        tracker.pageDidDisappear(1 ..< 2, frameKey: key)
        #expect(!accepts(350))
        tracker.recordViewportOffset(0, frameKey: key)
        #expect(accepts(24))
        #expect(!accepts(40))
        tracker.record(.init(index: 1, minY: 200, height: 20), for: last.id, frameKey: key)
        #expect(accepts(50))
        #expect(!accepts(350))
        tracker.beginFrame(.init(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil), blocks: [block])
        #expect(!accepts(0))
    }

    @Test func distantLandingTracksTheClipWithoutAnotherBlockCallback() {
        let block = PreviewBlock(kind: .paragraph, source: "Section 12479", lineRange: 49917 ... 49917)
        let tracker = PreviewVisibleBlockTracker()
        let key = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        tracker.beginFrame(key, blocks: [block])
        tracker.setViewportHeight(537)
        tracker.recordViewportOffset(750_325, frameKey: key)
        // The heading sits below the first hosted clip. Its content frame
        // stays fixed while the clip advances to the bottom of the document.
        tracker.record(.init(index: 0, minY: 751_740, height: 48), for: block.id, frameKey: key)
        #expect(!tracker.intersectsViewport(for: block.id, frameKey: key))
        tracker.recordViewportOffset(751_983 - 537, frameKey: key)
        #expect(tracker.intersectsViewport(for: block.id, frameKey: key))
        #expect(tracker.topVisibleBlock(frameKey: key, viewportHeight: 537)?.index == 0)
        tracker.recordViewportOffset(751_755, frameKey: key)
        #expect(tracker.topVisibleBlock(frameKey: key, viewportHeight: 537)?.offset == 15)
        tracker.pageDidDisappear(0 ..< 1, frameKey: key)
        #expect(!tracker.intersectsViewport(for: block.id, frameKey: key))
    }

    @Test func actualFramesWinAndStalePageFramesAreDropped() {
        let first = PreviewBlock(kind: .paragraph, source: "first", lineRange: 1 ... 2)
        let second = PreviewBlock(kind: .paragraph, source: "second", lineRange: 3 ... 4)
        let tracker = PreviewVisibleBlockTracker()
        let firstFrame = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let secondFrame = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        tracker.beginFrame(firstFrame, blocks: [first, second])
        tracker.record(.init(index: 0, minY: -30, height: 100), for: first.id, frameKey: firstFrame)
        tracker.record(.init(index: 1, minY: 70, height: 100), for: second.id, frameKey: firstFrame)
        #expect(tracker.topVisibleBlock(frameKey: firstFrame, viewportHeight: 100)?.index == 0)
        #expect(tracker.topVisibleBlock(frameKey: firstFrame, viewportHeight: 100)?.offset == 30)
        tracker.pageDidDisappear(0 ..< 1, frameKey: firstFrame)
        #expect(tracker.topVisibleBlock(frameKey: firstFrame, viewportHeight: 100)?.index == 1)
        tracker.beginFrame(secondFrame, blocks: [second])
        tracker.record(.init(index: 0, minY: -1, height: 100), for: first.id, frameKey: firstFrame)
        #expect(tracker.topVisibleBlock(frameKey: secondFrame, viewportHeight: 100)?.index == nil)
    }

    @Test func offscreenRetainedFrameCannotDriveEditor() {
        let block = PreviewBlock(kind: .paragraph, source: "below", lineRange: 5 ... 6)
        let tracker = PreviewVisibleBlockTracker()
        let frame = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        tracker.beginFrame(frame, blocks: [block])
        tracker.record(.init(index: 0, minY: 550, height: 40), for: block.id, frameKey: frame)
        #expect(tracker.topVisibleBlock(frameKey: frame, viewportHeight: 350)?.index == nil)
        tracker.record(.init(index: 0, minY: 340, height: 40), for: block.id, frameKey: frame)
        #expect(tracker.topVisibleBlock(frameKey: frame, viewportHeight: 350)?.index == 0)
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
