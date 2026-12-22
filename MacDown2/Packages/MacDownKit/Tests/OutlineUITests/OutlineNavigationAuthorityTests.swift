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

    @Test func jsonFocusUsesAVisibleAncestorAndDropsRemovedSelection() {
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

    @Test func anOrdinalFromAnotherSessionOrEarlierRowNeverTransfers() async throws {
        let session = MarkdownParseSession()
        let next = MarkdownParseSession()
        let outline = OutlineController()
        let text = "# Å\n"
        let first = await session.parseNow(text)
        let other = await next.parseNow(text)
        try #require(first != nil && first?.revision == other?.revision)
        outline.update(document: first, isMarkdown: true, formatName: "Markdown", documentIdentity: session.identity)
        let generation = outline.markdownRebuildCount
        outline.activate(0, from: generation)
        #expect(outline.consumeMarkdownJump(in: next, forLiveText: text) == nil)
        #expect(outline.pendingJumpLineRange == nil)
        outline.activate(0, from: generation)
        #expect(outline.consumeMarkdownJump(in: session, forLiveText: "# Å\n") == nil)
        outline.update(document: other, isMarkdown: true, formatName: "Markdown", documentIdentity: next.identity)
        outline.activate(0, from: generation)
        #expect(outline.pendingJumpLineRange == nil)
        outline.activate(0, from: outline.markdownRebuildCount)
        #expect(outline.consumeMarkdownJump(in: next, forLiveText: text) == 1 ... 1)
        #expect(outline.consumeMarkdownJump(in: next, forLiveText: text) == nil)
    }

    @Test func focusAndJSONActionsAreConsumedOnceAgainstTheCurrentList() {
        let outline = OutlineController()
        #expect(!outline.consumeListFocus())
        outline.requestFocus()
        #expect(outline.consumeListFocus())
        #expect(!outline.consumeListFocus())
        outline.updateJSON(result: JSONAnalyzer.analyze(#"{"number":2}"#), formatID: "json")
        let generation = outline.jsonRebuildCount
        outline.requestJSONFocus()
        #expect(outline.consumeListFocus())
        #expect(!outline.consumeListFocus())
        let text = #"{"number":33}"#
        outline.updateJSON(result: JSONAnalyzer.analyze(text), formatID: "json")
        outline.activateJSON("$.number", from: generation)
        #expect(outline.pendingJSONJumpSourceRange == nil)
        outline.activateJSON("$.number", from: outline.jsonRebuildCount)
        #expect(outline.consumeJSONJump(forLiveText: text) == 10 ..< 12)
        #expect(outline.consumeJSONJump(forLiveText: text) == nil)
    }
}
