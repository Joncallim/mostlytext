import Foundation
import MarkdownEngine
@testable import Preview
import Testing
import Textual

/// These tests need the full Preview module. The isolated math accessibility
/// probe builds the transport tests without the window and block views.
extension PreviewMathTransportTests {
    private func displayParser(
        for block: PreviewBlock, _ content: PreviewMathContent
    ) -> any MarkupParser {
        BlockView(
            block: block, sourceIdentity: "display", theme: .default(for: .light),
            linkResolver: .init(), resourceImageLoader: nil, resourceLoadID: nil, mathContent: content,
            onMathSourceAction: nil, onHeadingAction: nil, mermaidFenceView: nil, d2FenceView: nil,
            graphvizFenceView: nil
        ).parser
    }

    @Test func longParagraphKeepsSoftBreaksWithoutPerRunCoordinatesInDisplay() async throws {
        let document = String(repeating: "abcdefghijklmn\r\na\r\n", count: 900)
        let block = try await authoredBlock(document)
        let source = block.source
        try #require(source.utf8.elementsEqual(document.utf8.dropLast(2)))
        try #require(block.lineRange == 1 ... 1800)
        let input = try PreviewMathInput(source: source, replacements: [])
        let prepared = PreviewMathContent(blocks: [block.id: .parsed(input)])
        let parser = PreviewMathMarkupParser(input: input, attachments: [:])
        var expected = try parser.attributedString(for: source)
        try #require(expected.runs.count > 1800)
        try #require(expected.runs.contains { $0.markdownSourcePosition != nil })
        expected.markdownSourcePosition = nil

        for content in [PreviewMathContent.pending, prepared] {
            let displayed = try displayParser(for: block, content).attributedString(for: source)
            #expect(displayed.runs.allSatisfy { $0.markdownSourcePosition == nil })
            let equivalent = displayed == expected
            #expect(equivalent)
        }
    }

    private func authoredBlock(_ source: String) async throws -> PreviewBlock {
        let document = try await ParseEngine().parse(source, revision: 1)
        let blocks = PreviewBlock.blocks(from: document, text: source)
        try #require(blocks.count == 1)
        let block = try #require(blocks.first)
        let anchor = try #require(block.sourceAnchor)
        try #require(anchor.sourceSHA256 == document.sourceSHA256)
        try #require(anchor.range == 0 ..< block.source.utf16.count)
        return block
    }

    @Test func displayKeepsEquationIdentityAndStylesAfterCheckingSource() async throws {
        let source = "**before $x$ after** and `code` café e\u{301} 🌕"
        let block = try await authoredBlock(source)
        let marker = try replacement(in: source)
        let input = try PreviewMathInput(source: source, replacements: [marker])
        let attachments = [marker.id: attachment(marker.id)]
        let prepared = PreviewMathContent(blocks: [block.id: .parsed(input)], attachments: attachments)
        let parser = PreviewMathMarkupParser(input: input, attachments: attachments)
        var expected = try parser.attributedString(for: source)
        let displayed = try displayParser(for: block, prepared).attributedString(for: source)
        expected.markdownSourcePosition = nil
        #expect(displayed == expected)
        #expect(scalarText(displayed).utf8.elementsEqual(scalarText(expected).utf8))
        let math = try #require(displayed.runs.first { $0[PreviewMathSourceAttribute.self] == marker.id })
        #expect(math.textual.attachment?.accessibility?.label == "MT_SCALAR_MATH_" + marker.id.uuidString)
        #expect(math.inlinePresentationIntent?.contains(.stronglyEmphasized) == true)
    }

    @Test(arguments: [false, true])
    func displayOnlyUsesAuthorizedLinksAndImages(image: Bool) async throws {
        let source = image ? "![alt](/sample.png)" : "[label](/sample.png)"
        let block = try await authoredBlock(source)
        let reference = PreviewMathInput.Reference(
            range: 0 ..< source.utf16.count, destination: "/sample.png", kind: image ? .image : .link
        )
        let full = try PreviewMathInput(source: source, replacements: [], references: [reference])
        let prepared = PreviewMathContent(blocks: [block.id: .parsed(full)])
        let displayed = try displayParser(for: block, prepared).attributedString(for: source)
        #expect(displayed.runs.contains { (image ? $0.imageURL : $0.link)?.relativeString == "/sample.png" })
        #expect(displayed.runs.allSatisfy { $0.markdownSourcePosition == nil })

        let none = try PreviewMathInput(source: source, replacements: [])
        for content in [PreviewMathContent.pending, .init(blocks: [block.id: .parsed(none)])] {
            let refused = try displayParser(for: block, content).attributedString(for: source)
            #expect(scalarText(refused).utf8.elementsEqual(source.utf8))
            #expect(refused.runs.allSatisfy { $0.link == nil && $0.imageURL == nil })
        }
    }

    @Test(arguments: [false, true])
    func neighboringReferencesToOneDestinationKeepSeparateLabels(image: Bool) async throws {
        let prefix = image ? "!" : ""
        let first = prefix + "[left](/sample.png)"
        let source = first + prefix + "[right](/sample.png)"
        let block = try await authoredBlock(source)
        let references = [0 ..< first.utf16.count, first.utf16.count ..< source.utf16.count].map {
            PreviewMathInput.Reference(range: $0, destination: "/sample.png", kind: image ? .image : .link)
        }
        let input = try PreviewMathInput(source: source, replacements: [], references: references)
        let prepared = PreviewMathContent(blocks: [block.id: .parsed(input)])
        let parser = PreviewMathMarkupParser(input: input, attachments: [:])
        let original = try parser.attributedString(for: source)
        let displayed = try displayParser(for: block, prepared).attributedString(for: source)

        // Textual loads one attachment and copies one link per attributed run.
        func labels(_ text: AttributedString) -> [String] {
            text.runs.compactMap { run in
                let url = image ? run.imageURL : run.link
                guard url?.relativeString == "/sample.png" else { return nil }
                return scalarText(text[run.range])
            }
        }
        try #require(labels(original) == ["left", "right"])
        #expect(labels(displayed) == ["left", "right"])
        #expect(scalarText(displayed).utf8.elementsEqual(scalarText(original).utf8))
    }
}
