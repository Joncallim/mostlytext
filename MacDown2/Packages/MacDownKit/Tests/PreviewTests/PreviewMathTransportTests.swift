import Foundation
import MarkdownEngine
@testable import Preview
import Testing
import Textual

@MainActor
@Suite("Source-proven scalar-safe native math restoration", .serialized)
struct PreviewMathTransportTests {
    private let namespace = String(repeating: "B", count: 32)

    private func scalarText(_ value: some AttributedStringProtocol) -> String {
        String(String.UnicodeScalarView(value.unicodeScalars))
    }

    private func replacement(in source: String, id: UUID = UUID()) throws -> PreviewMathInput.Replacement {
        let range = (source as NSString).range(of: "$x$", options: .literal)
        try #require(range.location != NSNotFound)
        return .init(id: id, range: range.location ..< NSMaxRange(range), expectedSource: "$x$")
    }

    private func attachment(_ id: UUID) -> AnyAttachment {
        .math(latex: "x", style: .inline, sourceID: id)
            .withAccessibility(.init(label: "MT_SCALAR_MATH_" + id.uuidString))
    }

    @Test(arguments: ["\u{600}", "\u{301}", "\u{FE0F}", "\u{200C}", "👩🏽‍💻", "漢"])
    func originalScalarNeighborsAndOwnAttachmentAttributesSurvive(_ neighbor: String) throws {
        let source = neighbor + "$x$" + neighbor
        let occurrence = try replacement(in: source)
        let input = try PreviewMathInput(source: source, replacements: [occurrence], namespace: namespace)
        let parser = PreviewMathMarkupParser(input: input, attachments: [occurrence.id: attachment(occurrence.id)])
        let native = AttributedStringMarkdownParser(
            baseURL: nil,
            options: .init(appliesSourcePositionAttributes: true),
            syntaxExtensions: []
        )
        let raw = try native.attributedString(for: input.rewritten)
        let positions = raw.runs.compactMap { run -> [Int]? in
            guard let value = run.markdownSourcePosition else { return nil }
            return [value.startLine, value.startColumn, value.endLine, value.endColumn]
        }
        let data = try JSONSerialization.data(withJSONObject: [
            "neighbor": neighbor, "rewrittenUTF8Bytes": input.rewritten.utf8.count, "positions": positions,
        ], options: [.sortedKeys])
        try print("MOSTLYTEXT_SCALAR_SOURCE_POSITIONS " + #require(String(data: data, encoding: .utf8)))
        let actual = try parser.attributedString(for: source)
        #expect(scalarText(actual).utf8.elementsEqual((neighbor + "\u{FFFC}" + neighbor).utf8))
        let ownRuns = actual.runs.filter { $0[PreviewMathSourceAttribute.self] == occurrence.id }
        try #require(ownRuns.count == 1)
        let run = try #require(ownRuns.first)
        #expect(scalarText(actual[run.range]).utf8.elementsEqual("\u{FFFC}".utf8))
        #expect(run.textual.attachment?.accessibility?.label == "MT_SCALAR_MATH_" + occurrence.id.uuidString)
        #expect(!scalarText(actual).contains(input.family))
    }

    @Test func noRendererKeepsAuthoredSourceInsideTheOriginalMarkdownAttributes() throws {
        let source = "**before $x$ after**"
        let occurrence = try replacement(in: source)
        let input = try PreviewMathInput(source: source, replacements: [occurrence])
        let actual = try PreviewMathMarkupParser(input: input, attachments: [:]).attributedString(for: source)
        #expect(scalarText(actual).utf8.elementsEqual("before $x$ after".utf8))
        let own = try #require(actual.runs.first { $0[PreviewMathSourceAttribute.self] == occurrence.id })
        #expect(own.textual.attachment == nil)
        #expect(own.inlinePresentationIntent?.contains(.stronglyEmphasized) == true)
        #expect(scalarText(actual[own.range]).utf8.elementsEqual("$x$".utf8))
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func repairedImplicitKeysKeepActualReferenceTargetAttributes(_ ending: String) throws {
        let source = "[$x$][]"
        let occurrence = try replacement(in: source)
        let input = try PreviewMathInput(source: source, prefix: "[$x$]: /target \"title\"" + ending + ending,
                                         replacements: [occurrence], sourceEdits: [
                                             .init(range: 4 ..< 7, expectedSource: "][]", replacement: "][$x$]"),
                                         ], references: [
                                             .init(
                                                 range: 0 ..< source.utf16.count,
                                                 destination: "/target",
                                                 kind: .link
                                             ),
                                         ])
        let actual = try PreviewMathMarkupParser(input: input, attachments: [occurrence.id: attachment(occurrence.id)])
            .attributedString(for: source)
        let own = try #require(actual.runs.first { $0[PreviewMathSourceAttribute.self] == occurrence.id })
        #expect(own.link?.relativeString == "/target")
        #expect(own.textual.attachment != nil)
        #expect(scalarText(actual).utf8.elementsEqual("\u{FFFC}".utf8))
    }

    @Test func canonicalLookalikeReferenceKeysKeepTheirByteDistinctTargets() throws {
        let first = "é$x$"
        let second = "e\u{301}$x$"
        let source = "[" + first + "][] and [" + second + "][]"
        let literal = source as NSString
        let firstRange = literal.range(of: "$x$", options: .literal)
        let secondRange = literal.range(of: "$x$", options: .literal,
                                        range: NSRange(
                                            location: NSMaxRange(firstRange),
                                            length: literal.length - NSMaxRange(firstRange)
                                        ))
        let ids = [UUID(), UUID()]
        let replacements = [firstRange, secondRange].enumerated().map { index, range in
            PreviewMathInput.Replacement(
                id: ids[index],
                range: range.location ..< NSMaxRange(range),
                expectedSource: "$x$"
            )
        }
        let edits = zip([firstRange, secondRange], [first, second]).map { range, key in
            PreviewMathInput.SourceEdit(range: NSMaxRange(range) ..< (NSMaxRange(range) + 3),
                                        expectedSource: "][]", replacement: "][" + key + "]")
        }
        let prefix = "[" + first + "]: /caf%C3%A9\n[" + second + "]: /cafe%CC%81\n\n"
        let references = [first, second].map { key in
            let range = literal.range(of: "[" + key + "][]", options: .literal)
            let destination = key.utf8.elementsEqual(first.utf8) ? "/caf%C3%A9" : "/cafe%CC%81"
            return PreviewMathInput.Reference(
                range: range.location ..< NSMaxRange(range),
                destination: destination,
                kind: .link
            )
        }
        let input = try PreviewMathInput(source: source, prefix: prefix, replacements: replacements,
                                         sourceEdits: edits, references: references)
        let actual = try PreviewMathMarkupParser(
            input: input,
            attachments: Dictionary(uniqueKeysWithValues: ids.map { ($0, attachment($0)) })
        )
        .attributedString(for: source)
        let targets = try ids.map { id in
            try #require(actual.runs.first { $0[PreviewMathSourceAttribute.self] == id }?.link?.relativeString)
        }
        #expect(targets.map { Data($0.utf8) } == [Data("/caf%C3%A9".utf8), Data("/cafe%CC%81".utf8)])
    }

    @Test(arguments: ["`$x$`", "```\n$x$\n```", "[$x$]: /unused"])
    func codeAndInvisibleDefinitionsNeverMintAnAttachment(_ source: String) throws {
        let occurrence = try replacement(in: source)
        let input = try PreviewMathInput(source: source, replacements: [occurrence])
        let actual = try PreviewMathMarkupParser(input: input, attachments: [occurrence.id: attachment(occurrence.id)])
            .attributedString(for: source)
        #expect(scalarText(actual).utf8.elementsEqual(source.utf8))
        #expect(actual.runs.allSatisfy { $0.textual.attachment == nil && $0[PreviewMathSourceAttribute.self] == nil })
    }

    @Test func inlineHTMLTokensStayLiteralWhileTheirOrdinaryContentMayContainMath() throws {
        let source = "<span>$x$</span>"
        let occurrence = try replacement(in: source)
        let input = try PreviewMathInput(source: source, replacements: [occurrence])
        let actual = try PreviewMathMarkupParser(input: input, attachments: [occurrence.id: attachment(occurrence.id)])
            .attributedString(for: source)
        #expect(scalarText(actual).utf8.elementsEqual("<span>\u{FFFC}</span>".utf8))
        #expect(actual.runs
            .contains { $0[PreviewMathSourceAttribute.self] == occurrence.id && $0.textual.attachment != nil })
    }

    @Test(arguments: ["0Q", "999Q", "0X"])
    func entityDecodedMarkerForgeriesRecoverTheWholeVisibleBlock(_ suffix: String) throws {
        let source = "&#77;TEQ" + namespace + "Z" + suffix + " then $x$"
        let occurrence = try replacement(in: source)
        let input = try PreviewMathInput(source: source, replacements: [occurrence], namespace: namespace)
        let actual = try PreviewMathMarkupParser(input: input, attachments: [occurrence.id: attachment(occurrence.id)])
            .attributedString(for: source)
        #expect(scalarText(actual).utf8.elementsEqual(source.utf8))
        #expect(actual.runs.allSatisfy { $0.textual.attachment == nil })
    }

    @Test func missingDuplicatedAndForeignProvenanceAreRejectedBeforeRestoration() throws {
        let source = "$x$"
        let occurrence = try replacement(in: source)
        let input = try PreviewMathInput(source: source, replacements: [occurrence], namespace: namespace)
        let parser = PreviewMathMarkupParser(input: input, attachments: [occurrence.id: attachment(occurrence.id)])
        let native = AttributedStringMarkdownParser(
            baseURL: nil,
            options: .init(appliesSourcePositionAttributes: true),
            syntaxExtensions: []
        )
        let actual = try native.attributedString(for: input.rewritten)
        var duplicate = actual
        duplicate.append(actual)
        #expect(throws: PreviewMathInput.Failure.self) { try parser.restore(duplicate) }
        #expect(throws: PreviewMathInput.Failure.self) { try parser.restore(AttributedString("missing")) }
        #expect(throws: PreviewMathInput.Failure.self) { try parser.restore(AttributedString(input.rewritten)) }
        let foreignSource = "longer prefix " + input.rewritten
        let foreign = try native.attributedString(for: foreignSource)
        #expect(throws: PreviewMathInput.Failure.self) { try parser.restore(foreign) }
        let wrongSource = "changed $x$"
        #expect(try scalarText(parser.attributedString(for: wrongSource)).utf8.elementsEqual(wrongSource.utf8))
    }
}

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
