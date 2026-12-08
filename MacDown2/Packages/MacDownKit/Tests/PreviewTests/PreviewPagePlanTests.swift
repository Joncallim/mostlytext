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
        #expect(view.displayBlocks.count == 1)
        #expect(!view.usesPages)
    }
}
