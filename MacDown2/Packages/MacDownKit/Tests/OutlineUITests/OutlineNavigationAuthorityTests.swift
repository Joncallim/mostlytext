import JSONSupport
import MarkdownEngine
import OutlineUI
import Testing

@MainActor
struct OutlineNavigationAuthorityTests {
    @Test func aPublishedParseRetiresAJumpRequestedAgainstAnOlderRow() async throws {
        let session = MarkdownParseSession()
        let outline = OutlineController()
        let first = await session.parseNow("# A\n\n# B\n")
        outline.update(document: first, isMarkdown: true, formatName: "Markdown", documentIdentity: session.identity)
        outline.activate(1)
        try #require(outline.pendingJumpLineRange == 3 ... 3)
        let next = await session.parseNow("XYZ\n\n# A\n\n# B\n")
        outline.update(document: next, isMarkdown: true, formatName: "Markdown", documentIdentity: session.identity)
        #expect(outline.pendingJumpLineRange == nil)
        outline.activate(1)
        #expect(outline.pendingJumpLineRange == 5 ... 5)
    }

    @Test func jsonFocusUsesAVisibleAncestorAndDropsRemovedSelection() throws {
        let outline = OutlineController()
        outline.updateJSON(result: JSONAnalyzer.analyze(#"{"parent":{"child":42},"other":1}"#), formatID: "json")
        outline.jsonSelectedItemID = "$.parent.child"
        outline.jsonCollapsedItemIDs = ["$.parent"]
        outline.requestJSONFocus()
        #expect(outline.jsonSelectedItemID == "$.parent")
        outline.updateJSON(result: JSONAnalyzer.analyze(#"{"other":1}"#), formatID: "json")
        outline.requestJSONFocus()
        #expect(outline.jsonSelectedItemID == "$")
        outline.jsonCollapsedItemIDs = ["$"]
        outline.jsonSelectedItemID = "$.other"
        outline.requestJSONFocus()
        #expect(outline.jsonSelectedItemID == "$")
    }
}
