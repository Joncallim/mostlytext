import Foundation
import JSONSupport
import Testing

@Suite("Bounded JSON outline identities")
struct JSONOutlineLongPathTests {
    private func items(_ source: String) throws -> [ContentOutlineItem] {
        let analysis = JSONAnalyzer.analyze(source)
        try #require(analysis.isValid)
        return analysis.outlineItems
    }

    @Test func aLongKeyDoesNotExpandForEveryArrayElement() throws {
        let key = String(repeating: "a", count: 4096)
        let source = "{\"\(key)\":[" + Array(repeating: "0", count: 512).joined(separator: ",") + "]}"
        let roots = try items(source)
        let parent = try #require(roots.first?.children.first)
        #expect(parent.title == key)
        #expect(parent.children.count == 512)
        let ids = JSONOutlineBuilder.allIDs(roots)
        #expect(ids.count == 514)
        let bytes = ids.reduce(0) { $0 + $1.utf8.count }
        #expect(bytes <= 128 * ids.count)
        let longest = ids.map(\.utf8.count).max() ?? 0
        #expect(longest <= 128)
        #expect(JSONOutlineBuilder.visibleRows(roots, collapsed: [parent.id]).count == 2)
        for index in [0, 255, 511] {
            let row = parent.children[index]
            let found = try #require(JSONOutlineBuilder.item(withID: row.id, in: roots))
            #expect(found.sourceRange == row.sourceRange)
            #expect((source as NSString).substring(with: NSRange(found.sourceRange)) == "0")
        }
    }

    @Test func compactPathsPreserveExactKeysThroughSortingAndFormatting() throws {
        let long = String(repeating: "a.b", count: 144)
        let composed = long + "\u{e9}"
        let decomposed = long + "e\u{301}"
        let src = "{\"z\":0,\"\(composed)\":{\"b\":1},\"\(decomposed)\":{\"b\":2}}"
        let before = try items(src)
        let original = try #require(before.first?.children)
        let key = original[1].id
        #expect(key != original[2].id)
        let encoded = try JSONEncoder().encode(key)
        let escapedID = try #require(String(data: encoded, encoding: .utf8))
        let controls = try items("{\"\(long)\\u00e9\":{\"b\":1},\(escapedID):{\"b\":3}}")
        let rewritten = try #require(controls.first?.children)
        #expect(rewritten[0].id == key)
        #expect(rewritten[1].id != key)
        guard case let .formatted(sorted) = JSONFormatter.format(src, options: JSONFormatOptions(sortKeys: true))
        else {
            Issue.record("Expected sortable JSON")
            return
        }
        let after = try items(sorted)
        #expect(JSONOutlineBuilder.allIDs(before) == JSONOutlineBuilder.allIDs(after))
        let rows = JSONOutlineBuilder.visibleRows(after, collapsed: [key])
        #expect(!rows.contains { $0.item.title == "1" })
        #expect(rows.contains { $0.item.title == "2" })
        #expect(rows.contains { $0.item.id == "$.z" })
    }

    @Test func deepSimplePathsAndArrayIndicesShareTheBound() throws {
        let source = (0 ..< 32).reduce("1") { body, _ in "{\"abcdefghij\":[\(body)]}" }
        let root = try items(source)
        let ids = JSONOutlineBuilder.allIDs(root)
        #expect(ids.count == 65)
        #expect(ids.contains("$.abcdefghij[0]"))
        let longest = ids.map(\.utf8.count).max() ?? 0
        #expect(longest <= 128)
    }
}
