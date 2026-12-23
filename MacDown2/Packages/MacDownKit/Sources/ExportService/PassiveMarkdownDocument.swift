import Foundation
import MarkdownEngine

/// One immutable source for all passive Quick Look snapshots. Only a delimited
/// front-matter block needs a document parse before publishing ordinary GFM.
/// The worker can reuse that parse for math and diagrams.
public struct PassiveMarkdownDocument: Sendable {
    public let source: String
    public let parsed: MarkdownDocument?
    private let bodyStart: Int
    private let heading: String
    private let containers: [Range<Int>]

    public init(source: String, forContributions: Bool = false) async throws {
        self.source = source
        guard forContributions || FrontMatter.hasDelimitedBlock(in: source) else {
            containers = []
            parsed = nil
            bodyStart = 0
            heading = ""
            return
        }
        let document = try await ParseEngine().parse(source, revision: 1)
        parsed = document
        containers = ExportComposer.containerRanges(in: document)
        bodyStart = source.utf16.count - document.body.utf16.count
        let metadata = ExportMetadataResolver.resolve(
            frontMatter: document.frontMatter?.values, fileNameStem: nil,
            authoredFirstBlockIsHeading: ExportComposer.startsWithHeading(document.blocks.first)
        )
        heading = metadata.visibleTitle.map { "<h1>\(HTMLEscaping.escape($0))</h1>\n" } ?? ""
    }

    package func render(contributions: [ExportDerivedContribution], sourceGeneration: UInt) -> String {
        // Never splice fences without knowing the list and quote boundaries.
        guard contributions.isEmpty || parsed != nil else { return "" }
        let body = parsed?.body ?? source
        let rendered = ExportService.renderPassiveBody(
            body, startOffset: bodyStart, containers: containers,
            contributions: contributions, sourceGeneration: sourceGeneration
        )
        // A title must never hide an unsuccessful body render. If nothing
        // would be visible, let the caller keep the exact escaped source.
        if rendered.isEmpty {
            guard body.allSatisfy(\.isWhitespace) else { return "" }
        } else if Self.containsOnlyOmissions(rendered) {
            return ""
        }
        return heading + rendered
    }

    /// cmark replaces raw blocks and inline tags with inert comments. Empty
    /// paragraph wrappers around those comments still leave Finder blank.
    /// Look only for this narrow output grammar. Ordinary replies exit on
    /// their first visible token, without copying the full HTML string.
    private static func containsOnlyOmissions(_ rendered: String) -> Bool {
        let omission = "<!-- raw HTML omitted -->".utf8
        var bytes = rendered.utf8[...]
        var sawOmission = false
        while let first = bytes.first {
            switch first {
            case 9, 10, 13, 32:
                bytes.removeFirst()
            case 60:
                if bytes.starts(with: omission) {
                    sawOmission = true
                    bytes = bytes.dropFirst(omission.count)
                } else if bytes.starts(with: "<p>".utf8) {
                    bytes = bytes.dropFirst(3)
                } else if bytes.starts(with: "</p>".utf8) {
                    bytes = bytes.dropFirst(4)
                } else {
                    return false
                }
            default:
                return false
            }
        }
        return sawOmission
    }
}
