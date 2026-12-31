import CryptoKit
import Foundation
import MarkdownEngine
@testable import Preview
import Testing

@Suite("Original source authority on Preview blocks")
struct PreviewBlockSourceAnchorTests {
    @Test(arguments: ["\n", "\r\n", "\r"])
    func realSourceSlicesCarryTheirOwnExactOriginalRanges(_ ending: String) async throws {
        let source = "---\ntitle: Doc\n---\n\n# 漢😀\n\n\u{600}$x$\u{301} after\n".replacingOccurrences(
            of: "\n",
            with: ending
        )
        let document = try await ParseEngine().parse(source, revision: 1)
        let blocks = PreviewBlock.blocks(from: document, text: source)
        try #require(blocks.count == 2)
        for block in blocks {
            let anchor = try #require(block.sourceAnchor)
            #expect(anchor.sourceSHA256 == document.sourceSHA256)
            #expect(anchor.range.count == block.source.utf16.count)
            let actual = (source as NSString).substring(with: .init(
                location: anchor.range.lowerBound,
                length: anchor.range.count
            ))
            #expect(actual.utf8.elementsEqual(block.source.utf8))
        }
        #expect(PreviewBlock.blocks(from: document, text: source).map(\.id) == blocks.map(\.id))
    }

    @Test func canonicalEquivalentAndLengthMismatchedSourcesNeverAcquireAnOrigin() async throws {
        let source = "# é\n\n$x$"
        let document = try await ParseEngine().parse(source, revision: 1)
        for other in ["# e\u{301}\n\n$x$", "short", "# ë\n\n$x$"] {
            let blocks = PreviewBlock.blocks(from: document, text: other)
            #expect(!blocks.isEmpty)
            #expect(blocks.allSatisfy { $0.sourceAnchor == nil })
        }
    }

    @Test func onlyContainedAuthoredSlicesCanRetainAnOrigin() async throws {
        let source = "before\n\n$x$ after"
        let document = try await ParseEngine().parse(source, revision: 1)
        let original = try #require(PreviewBlock.blocks(from: document, text: source).last)
        let anchor = try #require(original.sourceAnchor)
        let range = (anchor.range.lowerBound + 4) ..< anchor.range.upperBound
        let slice = try #require(anchor.slice(range))
        #expect(slice.sourceSHA256 == anchor.sourceSHA256 && slice.range == range)
        #expect(anchor.slice(0 ..< anchor.range.upperBound) == nil)
        #expect(anchor.slice(anchor.range.lowerBound ..< (anchor.range.upperBound + 1)) == nil)
        #expect(anchor.slice(anchor.range.lowerBound ..< anchor.range.lowerBound) == nil)
        let generated = PreviewBlock(kind: original.kind, source: original.source, lineRange: original.lineRange)
        #expect(generated.sourceAnchor == nil)
        let wrongLength = PreviewBlock(
            kind: original.kind,
            source: "x",
            lineRange: original.lineRange,
            sourceAnchor: anchor
        )
        #expect(wrongLength.sourceAnchor == nil)
    }

    @Test func lineAndExactByteIdentityMatchesThePreviousSlicer() async throws {
        let text = "Caf\u{e9}\r\n\r\nCafe\u{301}\r\n\r\nCaf\u{e9}\r\n\r\n😀\u{0}🌊\r\n"
        let document = try await ParseEngine().parse(text, revision: 1)
        let blocks = PreviewBlock.blocks(from: document, text: text)
        try #require(blocks.count == 4)
        for block in blocks {
            let range = block.lineRange
            // The earlier implementation used these exact two Data values.
            var old = SHA256()
            old.update(data: Data("\(range.lowerBound):\(range.upperBound)\n".utf8))
            old.update(data: Data(block.source.utf8))
            let prefix = Array(old.finalize().prefix(16))
            var bytes = block.id.uuid
            #expect(withUnsafeBytes(of: &bytes) { $0.elementsEqual(prefix) })
        }
        #expect(Set(blocks.map(\.id)).count == 4)
    }

    @Test(arguments: [32771, 36867])
    func manySlicesKeepExactOrderAcrossBatchesAndDropStaleAuthority(_ count: Int) throws {
        // Check both a serial tail and an uneven second group after block 32,768. Use distinct
        // line numbers so swapping two copies of the same text cannot pass.
        let lines = (1 ... count).map { $0.isMultiple(of: 2) ? "é😀 \($0)" : "e\u{301}😀 \($0)" }
        let text = lines.joined(separator: "\r\n")
        let fingerprint = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        let blocks = lines.indices.map { index in
            let line = index + 1
            return MarkdownBlock(kind: .codeBlock(language: nil), lineRange: line ... line, codeContent: lines[index])
        }
        let document = MarkdownDocument(
            body: text, bodyLineOffset: 0, blocks: blocks, headings: [], frontMatter: nil,
            sourceMap: SourceMap(text: text), revision: 7, options: .default, sourceSHA256: fingerprint
        )
        let slices = PreviewBlock.blocks(from: document, text: text)
        try #require(slices.count == lines.count)
        var offset = 0
        for (index, slice) in slices.enumerated() {
            let expected = lines[index]
            let end = offset + expected.utf16.count
            guard slice.source.utf8.elementsEqual(expected.utf8),
                  slice.lineRange == blocks[index].lineRange,
                  slice.sourceAnchor?.range == offset ..< end,
                  slice.sourceAnchor?.sourceSHA256 == fingerprint,
                  slice.codeBlockContent?.utf8.elementsEqual(expected.utf8) == true
            else {
                Issue.record("Wrong content, order or origin for block \(index)")
                return
            }
            offset = end + 2
        }

        var changed = text
        changed.replaceSubrange(changed.index(before: changed.endIndex)..., with: "x")
        let unbound = PreviewBlock.blocks(from: document, text: changed)
        #expect(unbound.count == slices.count)
        #expect(unbound.allSatisfy { $0.sourceAnchor == nil && $0.codeBlockContent == nil })
        #expect(zip(unbound.dropLast(), slices.dropLast()).allSatisfy { $0.id == $1.id })
        #expect(unbound.last?.id != slices.last?.id)
    }
}
