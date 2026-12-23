import ExportService
import Foundation
@testable import QuickLookSource
import Testing

struct QuickLookFrontMatterTests {
    @Test(arguments: ["\n", "\r\n", "\r"])
    func derivedContentKeepsOriginalCoordinates(newline: String) async throws {
        let source = [
            "\u{FEFF}---", "title: '🌿 <tag> & Text'", "author: Secret", "...",
            "", "Body $x$ [link](https://invalid.example)", "",
        ].joined(separator: newline)
        let fallback = QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: source)
        let raw = try #require(String(data: fallback, encoding: .utf8))
        #expect(raw.contains("author: Secret"))
        let math = (source as NSString).range(of: "$x$")
        let title = (source as NSString).range(of: "Text")
        let items: [ExportDerivedContribution] = [
            .init(sourceRange: title.location ..< NSMaxRange(title), placement: .inline,
                  html: "<strong>REJECT_THIS</strong>", sourceGeneration: 7),
            .init(sourceRange: math.location ..< NSMaxRange(math), placement: .inline,
                  html: "<strong>STATIC_MATH</strong>", sourceGeneration: 7),
        ]
        let prepared = try await PassiveMarkdownDocument(source: source)
        for generation: UInt in [7, 8] {
            let data = try #require(QuickLookSourceFallback.renderedReplyHTML(
                for: prepared, contributions: items, sourceGeneration: generation
            ))
            let html = try #require(String(data: data, encoding: .utf8))
            #expect(html.contains("<h1>🌿 &lt;tag&gt; &amp; Text</h1>"))
            #expect(!html.contains("author: Secret"))
            #expect(!html.contains("REJECT_THIS"))
            #expect(!html.contains("invalid.example"))
            #expect(html.contains("STATIC_MATH") == (generation == 7))
            #expect(html.contains("$x$") == (generation != 7))
        }
    }

    @Test func deeplyNestedContainersAreSafeWhenPreparingMetadata() async throws {
        let source = "---\ntitle: Nested\n---\n" + String(repeating: ">", count: 20000) + " contents\n"
        let prepared = try await PassiveMarkdownDocument(source: source)
        #expect(prepared.parsed?.blocks.isEmpty == false)
    }

    @Test func thematicBreakDoesNotDelayOrdinaryMarkdownForATechnicalParse() async throws {
        for source in ["---\n\nOrdinary\n---", "---\nNo closer", "----\n\nContents"] {
            let initial = try await PassiveMarkdownDocument(source: source)
            #expect(initial.parsed == nil)
            let full = try await PassiveMarkdownDocument(source: source, forContributions: true)
            #expect(full.parsed != nil)
        }
    }

    @Test func metadataUsesExportsTitlePolicy() async throws {
        func reply(_ source: String) async throws -> String {
            let data = await QuickLookSourceFallback.replyHTML(
                forSource: source, contributions: [], sourceGeneration: 1
            )
            return try #require(String(data: data, encoding: .utf8))
        }
        let opening = "---\ntitle: Metadata\n---\n"
        #expect(try await reply(opening).contains("<h1>Metadata</h1>"))
        let authored = try await reply(opening + "Authored\n===\n\nText")
        #expect(authored.contains("<h1>Authored</h1>"))
        #expect(!authored.contains("Metadata"))
        let nonScalar = try await reply("---\ntitle: [One, Two]\n---\n\nBody")
        #expect(nonScalar.contains("<p>Body</p>"))
        #expect(!nonScalar.contains("One, Two"))
        #expect(try await reply("---\n\nVisible\n\n---\n").contains("<hr"))
        #expect(try await reply("---\nNo closing fence\n").contains("No closing fence"))
        let metadataOnly = "---\nauthor: <script>\n---\n"
        let data = QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: metadataOnly)
        let fallback = try #require(String(data: data, encoding: .utf8))
        #expect(try await reply(metadataOnly) == fallback)
        let inline = try await reply(opening + "<i>Visible</i>")
        #expect(inline.contains("Visible"))
        #expect(!inline.contains("<i>"))
    }

    @Test(arguments: [
        "<h1>Hi</h1>\n\n<div>Example</div>", "<i></i>", "<span aria-hidden=\"true\"></span>",
        "> <div>Example</div>", "# <i></i>", "> - **<i></i>**", "2. <span></span>",
        "[<i></i>](./empty.md)", "[<i></i>](./empty.md \"This title has enough text to exceed 32 bytes\")",
    ])
    func omittedRawHTMLCannotReplaceTheReadableSourceWithAnEmptyReply(markup: String) async throws {
        for metadata in ["", "---\nauthor: Private\n---\n", "---\ntitle: Metadata\n---\n"] {
            let source = metadata + markup
            let prepared = try await PassiveMarkdownDocument(source: source)
            let reply = QuickLookSourceFallback.renderedReplyHTML(for: prepared, contributions: [], sourceGeneration: 1)
            #expect(reply == nil)
            let fallback = await QuickLookSourceFallback.replyHTML(
                forSource: source, contributions: [], sourceGeneration: 1
            )
            #expect(fallback == QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: source))
            let mixed = await QuickLookSourceFallback.replyHTML(
                forSource: source + "\n\n**Visible**", contributions: [], sourceGeneration: 1
            )
            let html = try #require(String(data: mixed, encoding: .utf8))
            #expect(html.contains("<strong>Visible</strong>"))
            #expect(!html.contains("<div>Example</div>"))
        }
    }

    @Test func rawOmissionDoesNotHideAVisibleElement() async throws {
        for (source, visible) in [
            ("---", "<hr"),
            ("![alt](image.png)", "<img"),
            ("[visible](./empty.md)", ">visible</a>"),
            ("`x`", "<code>x</code>"),
        ] {
            let prepared = try await PassiveMarkdownDocument(source: "> <div>hidden</div>\n\n" + source)
            let rendered = QuickLookSourceFallback.renderedReplyHTML(
                for: prepared, contributions: [], sourceGeneration: 1
            )
            let text = try #require(rendered.flatMap { String(data: $0, encoding: .utf8) })
            #expect(text.contains(visible))
        }
    }

    @Test(arguments: ["", "---\ntitle: Release 🗂\n---\n"])
    func nestedFencesPreserveTheirContainer(metadata: String) async throws {
        for (prefix, fence, suffix) in [
            ("", "- ~~~dot\n  graph {a -- b}\n  ~~~\n", "- after\n"),
            ("> before\n>\n", "> ~~~dot\n> graph {a -- b}\n> ~~~\n", ">\n> after\n"),
        ] {
            let source = metadata + prefix + fence + suffix
            let span = (source as NSString).range(of: fence)
            let plain = await QuickLookSourceFallback.replyHTML(
                forSource: source, contributions: [], sourceGeneration: 1
            )
            // The scanner ends at the last fence character. Also reject a
            // range that would consume the following line terminator.
            for end in [NSMaxRange(span) - 1, NSMaxRange(span)] {
                let contribution = ExportDerivedContribution(
                    sourceRange: span.location ..< end, placement: .block,
                    html: "<strong>Misplaced</strong>", sourceGeneration: 1
                )
                let derived = await QuickLookSourceFallback.replyHTML(
                    forSource: source, contributions: [contribution], sourceGeneration: 1
                )
                #expect(derived == plain)
                let body = try #require(String(data: derived, encoding: .utf8))
                #expect(body.contains("language-dot"))
                #expect(body.contains("after"))
            }
        }
    }
}
