import Foundation
import JSONSupport
import OutlineUI
import Testing

@MainActor
@Suite("JSON outline exact source")
struct JSONOutlineExactSourceTests {
    @Test func canonicalUnicodeEditRebuildsOriginalSourceRanges() throws {
        let decomposed = "{\"name\":\"e\u{301}\"}"
        let composed = "{\"name\":\"\u{E9}\"}"
        for (before, after) in [(decomposed, composed), (composed, decomposed)] {
            let controller = OutlineController()
            controller.updateJSON(result: JSONAnalyzer.analyze(before), formatID: "json")
            controller.updateJSON(result: JSONAnalyzer.analyze(after), formatID: "json")
            #expect(controller.jsonRebuildCount == 2)
            #expect(controller.jsonItems.first?.sourceRange.upperBound == after.utf16.count)
            let leaf = try #require(controller.jsonItems.first?.children.first)
            controller.activateJSON(leaf.id)
            let range = try #require(controller.pendingJSONJumpSourceRange)
            let expected = try #require(JSONAnalyzer.analyze(after).outlineItems.first?.children.first?.sourceRange)
            #expect(range == expected)

            controller.updateJSON(result: JSONAnalyzer.analyze(after), formatID: "json")
            #expect(controller.jsonRebuildCount == 2)
        }
    }

    @Test func jumpsRequireTheLiveBufferToMatchTheDisplayedResult() throws {
        let before = #"{"a":123}"#
        let after = #"{"a": 123}"#
        let controller = OutlineController()
        controller.updateJSON(result: JSONAnalyzer.analyze(before), formatID: "json")
        let leafID = try #require(controller.jsonItems.first?.children.first?.id)

        // The live edit exists while the outline still displays the prior result.
        controller.activateJSON(leafID)
        #expect(controller.consumeJSONJump(forLiveText: after) == nil)
        #expect(controller.pendingJSONJumpSourceRange == nil)

        // Publication between the click and consumption cannot validate the old range.
        controller.activateJSON(leafID)
        controller.updateJSON(result: JSONAnalyzer.analyze(after), formatID: "json")
        #expect(controller.consumeJSONJump(forLiveText: after) == nil)

        controller.activateJSON(leafID)
        #expect(controller.consumeJSONJump(forLiveText: after) == 6 ..< 9)
        #expect(controller.consumeJSONJump(forLiveText: after) == nil)
    }
}
