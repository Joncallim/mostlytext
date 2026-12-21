import Foundation
@testable import MarkdownEngine
import Testing

struct MarkdownDocumentEqualityTests {
    @Test func differentParseMetadataRejectsWithoutReadingTheBody() {
        let probe = ObservedBody()
        let original = document(probe as String)
        let matching = document(ObservedBody.sample)
        let next = document(ObservedBody.sample, revision: 2)
        let rebound = document(ObservedBody.sample, digest: "other")
        let reconfigured = document(ObservedBody.sample, options: .init(blockDirectives: true))

        let baseline = probe.reads
        #expect(original != next)
        #expect(original != rebound)
        #expect(original != reconfigured)
        #expect(probe.reads == baseline)

        // Confirm this bridge actually observes a comparison on the test runtime.
        #expect(original == matching)
        #expect(probe.reads > baseline)
    }

    @Test func matchingMetadataDoesNotProveEquality() {
        let original = document("A")
        #expect(original != document("B"))
        #expect(original != document("A", blocks: [MarkdownBlock(kind: .paragraph, lineRange: 1 ... 1)]))
        #expect(document("A", digest: nil) != document("B", digest: nil))
        #expect(document("Å", digest: nil) == document("Å", digest: nil))
        #expect(document("Å", digest: MarkdownSourceFingerprint.sha256("Å")) !=
            document("Å", digest: MarkdownSourceFingerprint.sha256("Å")))
    }

    private func document(
        _ body: String, revision: Int = 1, digest: String? = "same",
        options: MarkdownParseOptions = .default, blocks: [MarkdownBlock] = []
    ) -> MarkdownDocument {
        MarkdownDocument(
            body: body, bodyLineOffset: 0, blocks: blocks, headings: [], frontMatter: nil,
            sourceMap: SourceMap(text: body), revision: revision, options: options, sourceSHA256: digest
        )
    }
}

/// Track accesses to a bridged body without setting a machine-dependent time limit.
private final class ObservedBody: NSString {
    static let sample = String(repeating: "hello î", count: 64)
    private let content = ObservedBody.sample as NSString
    private(set) var reads = 0

    override var length: Int {
        content.length
    }

    override func character(at index: Int) -> unichar {
        reads += 1
        return content.character(at: index)
    }

    override func getCharacters(_ buffer: UnsafeMutablePointer<unichar>, range: NSRange) {
        reads += range.length
        content.getCharacters(buffer, range: range)
    }

    override func copy(with _: NSZone? = nil) -> Any {
        self
    }
}
