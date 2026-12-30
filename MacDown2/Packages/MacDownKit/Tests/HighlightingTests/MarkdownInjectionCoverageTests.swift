import Foundation
@testable import Highlighting
import SwiftTreeSitter
import SwiftTreeSitterLayer
import Testing
import TreeSitterMarkdown
import TreeSitterMarkdownInline
import TreeSitterMarkdownInlineResources
import TreeSitterMarkdownResources

@Suite("Moved Markdown injection capture coverage", .serialized)
struct MarkdownInjectionCoverageTests {
    /// Independent offsets catch truncating, joining or shifting disjoint inline ranges.
    /// The opt-in count matches the number of inline ranges in the 1 MB highlight fixture.
    @Test @MainActor func separatedUnicodeParagraphsKeepEveryInlineRange() throws {
        let large = ProcessInfo.processInfo.environment["MACDOWN_VIEWPORT_BUDGET_BENCH"] == "1"
        let count = large ? 46512 : 256
        let paragraph = "📝 **café** and `x`"
        let block = paragraph + "\n\n"
        let stride = block.utf16.count
        let width = paragraph.utf16.count
        let source = String(repeating: block, count: count)
        let registry = GrammarRegistry()
        let start = ContinuousClock.now
        let snapshot = try MarkdownSectionParser.snapshot(source: source, registry: registry)
        let elapsed = ContinuousClock.now - start
        let inline = try #require(snapshot.sublayerSnapshots.first?.rootSnapshot.tree)
        let ranges = inline.includedRanges
        try #require(ranges.count == count)
        let mismatch = ranges.indices.first { index in
            ranges[index].bytes.range != NSRange(location: index * stride, length: width)
        }
        #expect(mismatch == nil)
        let cache = try MarkdownSectionCache(source: source, snapshot: snapshot)
        for index in [0, count / 2, count - 1] {
            let span = NSRange(location: index * stride, length: width)
            let actual = try cache.tokens(in: span)
            let expected = try snapshot.highlights(in: span, provider: source.predicateTextProvider)
            // Derive the two expected styles from this literal, independently of the parser.
            let bold = NSRange(location: span.location + 3, length: 8)
            let code = NSRange(location: span.location + 16, length: 3)
            #expect(actual.contains { $0.name == "markup.bold" && $0.range == bold })
            #expect(actual.contains { $0.name == "markup.raw" && $0.range == code })
            #expect(actual.map(\.name) == expected.map(\.name))
            #expect(actual.map(\.range) == expected.map(\.range))
        }
        if large {
            print("MARKDOWN_INLINE ranges=\(count) utf16=\(source.utf16.count) snapshot=\(elapsed)")
        }
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func newlineReplacementKeepsTheRemainingInlineParagraph(ending: String) throws {
        let root = try LanguageConfiguration(tree_sitter_markdown(), name: "Markdown",
                                             queriesURL: #require(TreeSitterMarkdownResources.queriesURL))
        // Retain the default reuse policy to test query coverage independently.
        let inline = try LanguageConfiguration(tree_sitter_markdown_inline(), name: "MarkdownInline",
                                               queriesURL: #require(TreeSitterMarkdownInlineResources.queriesURL))
        let configuration = LanguageLayer.Configuration(languageProvider: { $0 == "markdown_inline" ? inline : nil })
        let before = "*café **bold** `code`*" + ending + ending + "Later **strong**." + ending
        let after = (before as NSString).replacingCharacters(in: NSRange(location: 1, length: 1), with: ending)
        let edited = try LanguageLayer(languageConfig: root, configuration: configuration)
        _ = edited.replaceContent(with: before)
        let prefix = Array(after.utf16.prefix(1 + ending.utf16.count))
        let row = prefix.filter { $0 == 10 }.count
        let lineStart = prefix.lastIndex(of: 10).map { $0 + 1 } ?? 0
        _ = edited.didChangeContent(.init(string: after), using: InputEdit(
            startByte: 2, oldEndByte: 4, newEndByte: UInt32((1 + ending.utf16.count) * 2),
            startPoint: Point(row: 0, column: 2), oldEndPoint: Point(row: 0, column: 4),
            newEndPoint: Point(row: row, column: (prefix.count - lineStart) * 2)
        ), resolveSublayers: false)
        // Resolve only the changed prefix. The replacement inline capture
        // starts exactly beyond this window, inside the old capture's extent.
        _ = try edited.resolveSublayers(
            with: .init(string: after),
            in: IndexSet(integersIn: 0 ..< (1 + ending.utf16.count))
        )
        let fresh = try LanguageLayer(languageConfig: root, configuration: configuration)
        _ = fresh.replaceContent(with: after)
        let actualTree = try #require(edited.snapshot()?.sublayerSnapshots.first?.rootSnapshot.tree)
        let expectedTree = try #require(fresh.snapshot()?.sublayerSnapshots.first?.rootSnapshot.tree)
        #expect(edited.snapshot()?.rootSnapshot.tree.rootNode?.sExpressionString == fresh.snapshot()?.rootSnapshot.tree
            .rootNode?.sExpressionString)
        #expect(actualTree.includedRanges == expectedTree.includedRanges)
        let range = IndexSet(integersIn: 0 ..< after.utf16.count)
        let actual = try edited.executeQuery(.highlights, in: range)
            .resolve(with: .init(textProvider: after.predicateTextProvider)).highlights()
        let expected = try fresh.executeQuery(.highlights, in: range)
            .resolve(with: .init(textProvider: after.predicateTextProvider)).highlights()
        #expect(actual == expected)
    }
}
