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
