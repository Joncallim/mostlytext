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
    /// headings, paragraphs, quotes and lists around them still leave Finder blank.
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
                } else if bytes.starts(with: "<a href=\"\" title=\"".utf8) {
                    // cmark escapes title quotes. Walk to the closing quote
                    // without copying a potentially long title as a tag.
                    let title = bytes.dropFirst("<a href=\"\" title=\"".utf8.count)
                    guard let quote = title.firstIndex(of: 34), title[quote...].starts(with: "\">".utf8)
                    else { return false }
                    bytes = title[quote...].dropFirst(2)
                } else if let end = bytes.prefix(32).firstIndex(of: 62),
                          let tag = String(bytes: bytes[...end], encoding: .utf8), isWrapper(tag) {
                    bytes = bytes[bytes.index(after: end)...]
                } else {
                    return false
                }
            default:
                return false
            }
        }
        return sawOmission
    }

    /// Only skip exact, non-content tags emitted by the passive renderer.
    /// Keep rules, images, escaped code and any unfamiliar contribution.
    private static func isWrapper(_ tag: String) -> Bool {
        switch tag {
        case "<p>", "</p>", "<blockquote>", "</blockquote>", "<br />",
             "<h1>", "</h1>", "<h2>", "</h2>", "<h3>", "</h3>",
             "<h4>", "</h4>", "<h5>", "</h5>", "<h6>", "</h6>",
             "<ul>", "</ul>", "<ol>", "</ol>", "<li>", "</li>",
             "<strong>", "</strong>", "<em>", "</em>", "<del>", "</del>", "<a href=\"\">", "</a>":
            return true
        default:
            let prefix = "<ol start=\""
            guard tag.hasPrefix(prefix), tag.hasSuffix("\">") else { return false }
            let digits = tag.dropFirst(prefix.count).dropLast(2)
            return (1 ... 9).contains(digits.utf8.count) && digits.utf8.allSatisfy { (48 ... 57).contains($0) }
        }
    }
}
