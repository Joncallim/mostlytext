import Foundation
import MarkdownEngine
@testable import Preview
import Testing
import Themes

struct PreviewPagePlanTests {
    @Test func boundariesRemainContiguousAndTargetable() {
        #expect(!PreviewPagePlan.usesPages(blockCount: 512))
        #expect(PreviewPagePlan.usesPages(blockCount: 513))
        let plan = PreviewPagePlan(blockCount: 24962)
        #expect(plan.pages.count == 391)
        #expect(plan.pages.first?.range == 0 ..< 64)
        #expect(plan.pages.last?.range == 24960 ..< 24962)
        #expect(PreviewPagePlan.pageID(forBlockIndex: 24961) == 24960)
        #expect(plan.pages.flatMap(\.range) == Array(0 ..< 24962))
    }

    @Test func farRequestMountsTheDestinationWithBothAdjacentPages() {
        var window = PreviewPageWindow(blockCount: 24962)
        #expect(window.mounted == 0 ..< 2)
        let destination = 20000 / PreviewPagePlan.pageSize
        window.mount(destination: destination, viewportHeight: 500)
        #expect(window.mounted == 311 ..< 314)
        #expect(window.page(at: window.leadingExtent) == 311)
        #expect(window.page(at: window.leadingExtent + window.extent(of: 311)) == destination)

        window.mount(destination: 390, viewportHeight: 500)
        #expect(window.mounted == 388 ..< 391)
        #expect(window.trailingExtent == 0)
        #expect(window.extent(of: 390) == 60)
    }

    @Test func staleOffsetCannotSettleAJumpBackToTheFirstPage() {
        var window = PreviewPageWindow(blockCount: 24962)
        let height: CGFloat = 568
        window.mount(destination: 20000 / PreviewPagePlan.pageSize, viewportHeight: height)
        window.mount(destination: 0, viewportHeight: height)
        #expect(window.mounted == 0 ..< 2)

        let staleOffset: CGFloat = 11044 - 16
        #expect(!window.covering(offset: staleOffset, viewportHeight: height).contains(0))
        #expect(window.landingRange(offset: staleOffset, viewportHeight: height, destination: 0) == nil)
        #expect(window.landingRange(offset: 0, viewportHeight: height, destination: 0) == 0 ..< 2)
    }

    @Test func measuredPageExtentSurvivesUnmountAndRetainsOffsets() {
        var window = PreviewPageWindow(blockCount: 24962)
        let original = window.leadingExtent
        window.record(height: 2400, for: 0)
        #expect(window.leadingExtent == original)
        #expect(window.page(at: 2399) == 0)
        #expect(window.page(at: 2400) == 1)

        window.mount(destination: 312, viewportHeight: 500)
        let farExtent = window.leadingExtent
        window.record(height: 4300, for: 312)
        #expect(window.leadingExtent == farExtent)

        window.mount(destination: 389, viewportHeight: 500)
        #expect(window.extent(of: 312) == 4300)
        window.mount(destination: 313, viewportHeight: 500)
        let measuredStep = window.leadingExtent - farExtent
        #expect(measuredStep == CGFloat(1920))
    }

    @Test func distantPageIgnoresRoundingEchoesButAcceptsRealReflow() {
        var window = PreviewPageWindow(blockCount: 24962)
        window.mount(destination: 195, viewportHeight: 533)
        window.record(height: 3536.733333333376, for: 194)
        let previous = window.end(of: 194)
        let last = window.end(of: 390)

        // The installed app hung on line 24963. In the trace the measured
        // height followed the previous provisional floor by about 3.9e-11 pt.
        for sign: CGFloat in [1, -1] {
            let echoed = window.extent(of: 194) + sign * 0.000000000039
            #expect(!window.needsHeightUpdate(echoed, for: 194))
            window.record(height: echoed, for: 194)
            #expect(window.end(of: 194) == previous)
            #expect(window.end(of: 390) == last)
        }

        let resized = window.extent(of: 194) + 0.125
        #expect(window.needsHeightUpdate(resized, for: 194))
        window.record(height: resized, for: 194)
        #expect(window.end(of: 194) == previous + 0.125)
        #expect(window.end(of: 390) == last + 0.125)
    }

    @Test func stationaryFarEditAndUndoDoNotRequireAnotherScrollEvent() {
        var window = PreviewPageWindow(blockCount: 24962)
        window.record(height: 3750, for: 0)
        window.mount(destination: 312, viewportHeight: 568)
        let prefix = window.leadingExtent

        // Replacing line 40000 can keep the block count, split a paragraph
        // or merge it again. No offset or height callback is guaranteed.
        for count in [24962, 24963, 24962, 24961, 24962] {
            window = window.resized(to: count)
            #expect(window.mounted == 311 ..< 314)
            #expect(window.leadingExtent == prefix)
            #expect(window.extent(of: 0) == 3750)
            #expect(window.end(of: 312) == prefix + 3840)
            #expect(window.landingRange(offset: 0, viewportHeight: 568, destination: 312) == nil)
        }
        let shortened = window.resized(to: 577)
        #expect(shortened.mounted == 7 ..< 10)
        #expect(shortened.trailingExtent == 0)
        #expect(shortened.extent(of: 9) == 30)
        #expect(shortened.resized(to: 0).mounted.isEmpty)
        #expect(shortened.resized(to: 512).resized(to: 513).mounted == 0 ..< 2)
    }

    @MainActor
    @Test func newPageUsesTheRetainedSourceLineWithoutWaitingForHeights() {
        let controller = ScrollSyncController(map: ScrollSyncMap(entries: [
            .init(lineRange: 1 ... 39999, blockIndex: 0), .init(lineRange: 40000 ... 40001, blockIndex: 1),
        ]))
        controller.editorDidScroll(toLine: 1)
        controller.queueHeadingJump(toLine: 40000, animated: false) { true }
        #expect(controller.consumeHeadingJump()?.block.blockIndex == 1)
        controller.update(map: ScrollSyncMap(entries: [
            .init(lineRange: 1 ... 39998, blockIndex: 0), .init(lineRange: 39999 ... 39999, blockIndex: 1),
            .init(lineRange: 40000 ... 40000, blockIndex: 2),
        ]))
        #expect(controller.restoredPreviewTarget()?.blockIndex == 2)
        controller.update(map: ScrollSyncMap(blocks: []))
        #expect(controller.restoredPreviewTarget() == nil)
    }

    @MainActor
    @Test func resizingTallBlockRefinesTheSameLocalReadingOffset() throws {
        let controller = ScrollSyncController(
            map: ScrollSyncMap(entries: [.init(lineRange: 1 ... 20, blockIndex: 0)]),
            blockHeights: [0: 1600]
        )
        controller.previewVisibleBlockDidChange(index: 0, offsetWithinBlock: 400)
        let target = try #require(controller.restoredPreviewTarget())
        let request = UUID()
        let block = UUID()
        func ready(_ height: CGFloat) -> PreviewPagedReadySignal {
            PreviewPagedReadySignal(
                requestID: request, blockID: block, height: 1600, pageEnd: 1600, contentOrigin: 0,
                viewportHeight: height
            )
        }
        #expect(ready(400) == ready(400))
        #expect(ready(400) != ready(800))
        let before = controller.previewScrollTarget(forFraction: 0, viewportHeight: 400, preciseBlock: target)
        let after = controller.previewScrollTarget(forFraction: 0, viewportHeight: 800, preciseBlock: target)
        #expect(before?.anchorY == 1.0 / 3)
        #expect(after?.anchorY == 0.5)
    }

    @Test func tallViewportCoversShortPagesAtTheBeginningAndEnd() {
        var window = PreviewPageWindow(blockCount: 640)
        for page in window.pages.indices {
            window.record(height: 64, for: page)
        }
        #expect(window.covering(offset: 0, viewportHeight: 500) == 0 ..< 9)

        window.mount(destination: 9, viewportHeight: 500)

        #expect(window.mounted == 1 ..< 10)
        #expect(window.trailingExtent == 0)
    }

    @Test func productionBlockSpacingBoundsMountedPagesInATallViewport() {
        var window = PreviewPageWindow(blockCount: 24962)
        // Even a block with no painted content keeps its inter-block gap.
        let gap = PreviewTypography.gapAbove(.paragraph)
        for index in window.pages.indices {
            let page = window.pages[index]
            let gaps = page.range.count - (index == 0 ? 1 : 0)
            window.record(height: CGFloat(gaps) * gap, for: index)
        }
        let height: CGFloat = 2160
        let extent = window.leadingExtent + window.trailingExtent
            + window.mounted.reduce(0) { $0 + window.extent(of: $1) }
        let peak = stride(from: CGFloat.zero, through: extent, by: gap).reduce(0) {
            max($0, window.covering(offset: $1, viewportHeight: height).count)
        }
        #expect(peak <= 7)
    }

    @MainActor
    @Test func mismatchedLargeParseUsesItsSingleLiteralFallbackBlock() async throws {
        let parsedSource = String(repeating: "# Heading\n\nparagraph\n\n", count: 300)
        let parsed = try await ParseEngine().parse(parsedSource, revision: 1)
        #expect(parsed.blocks.count > PreviewPagePlan.eagerBlockLimit)
        let mismatchedText = "# Short replacement\n"
        let view = TextualMarkdownPreview(
            document: parsed, text: mismatchedText,
            theme: PreviewTheme(theme: BundledThemes.light)
        )
        let first = try #require(view.displayBlocks.first)
        #expect(first.source == mismatchedText)
        #expect(view.displayBlocks.count == 1)
        #expect(!view.usesPages)
        // A fallback has a generated ID. Reading another block's layout in
        // the same view must not reconstruct the frame and change that ID.
        #expect(view.displayBlocks.first?.id == first.id)
    }
}

extension PreviewPagePlanTests {
    @Test func provisionalIntersectionThenStaleZeroCannotUnmountAnUnverifiedJump() {
        var window = PreviewPageWindow(blockCount: 24962)
        window.record(height: 5128.8, for: 0)
        window.record(height: 2190, for: 388)
        window.record(height: 2190, for: 389)
        window.mount(destination: 389, viewportHeight: 533)
        let block = UUID()
        let frame = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        var jump = PreviewPagedNavigation(
            id: UUID(), blockID: block, target: .init(blockIndex: 24958, localProgress: 0),
            frameKey: frame, animated: true
        )
        // A real cold Outline jump received these two offsets 2.65 ms apart.
        func range(_ offset: CGFloat, intersects: Bool) -> Range<Int>? {
            jump.rangeDuringLanding(in: window, offset: offset, viewportHeight: 533, intersects: intersects)
        }
        #expect(range(752_057, intersects: true)?.contains(389) == true)
        #expect(range(0, intersects: false) == nil)
        #expect(range(0, intersects: true) == nil)
        #expect(range(752_057, intersects: false) == nil)
        func measurement(_ origin: Double) -> PreviewPagedReadySignal {
            .init(requestID: jump.id, blockID: block, height: 14, pageEnd: window.end(of: 389),
                  contentOrigin: origin, viewportHeight: 533)
        }
        let ready = measurement(752_438.875)
        jump.ready = ready
        #expect(jump.landing == .measuring)
        jump.landing = .correcting
        #expect(range(0, intersects: false) == nil)
        #expect(jump.landing != .verified)
        jump.landing = .verified
        jump.ready = nil
        jump.ready = ready
        #expect(jump.landing == .measuring)
        jump.landing = .verified
        jump.ready = measurement(752_480)
        #expect(jump.landing == .measuring)
    }
}
