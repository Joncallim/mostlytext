@testable import Preview
import Testing

struct PreviewPagePlanTests {
    @Test func boundariesRemainContiguousAndTargetable() {
        #expect(!PreviewPagePlan.usesPages(blockCount: 512))
        #expect(PreviewPagePlan.usesPages(blockCount: 513))
        let plan = PreviewPagePlan(blockCount: 24_962)
        #expect(plan.pages.count == 391)
        #expect(plan.pages.first?.range == 0 ..< 64)
        #expect(plan.pages.last?.range == 24_960 ..< 24_962)
        #expect(PreviewPagePlan.pageID(forBlockIndex: 24_961) == 24_960)
        #expect(plan.pages.flatMap(\.range) == Array(0 ..< 24_962))
    }
}
