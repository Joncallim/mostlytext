import Contributions
import ExportService
import Foundation
import MarkdownEngine
@testable import QuickLookD2Native
import Testing

@Suite("Native D2 Quick Look")
@MainActor
struct QuickLookD2NativeTests {
    @Test(.timeLimit(.minutes(1)))
    func nativeSVGReplacesOnlyItsFenceThroughPassiveComposition() async throws {
        let source = "Before\n\n```d2\na -> b\n```\n\nAfter\n"
        let document = try await ParseEngine().parse(source, revision: 1)
        var snapshots: [[ContributionResult]] = []
        let results = QuickLookD2Native.render(
            document: document, sourceText: source, generation: 1,
            publishDeadline: ProcessInfo.processInfo.systemUptime + 10,
            onAccepted: { snapshots.append($0) }
        )
        #expect(snapshots.count == 1)
        #expect(results.count == 1)
        let content = try #require(results.first?.content)
        guard case let .html(svg) = content.representation else {
            Issue.record("Native D2 did not return SVG HTML")
            return
        }
        let html = ExportService.renderPassiveMarkdownFragment(
            source,
            contributions: [
                ExportDerivedContribution(
                    sourceRange: content.sourceRange, placement: .block, html: svg, sourceGeneration: 1
                ),
            ],
            sourceGeneration: 1
        )
        #expect(html.contains("<svg"))
        #expect(html.contains("Before"))
        #expect(html.contains("After"))
        #expect(!html.contains("```d2"))
        #expect(!html.contains("url(#streaks-"))
    }

    @Test(.timeLimit(.minutes(1)))
    func malformedAndOversizedFencesKeepTheirAuthoredSource() async throws {
        for body in ["a: {", String(repeating: "a", count: 65537)] {
            let source = "```d2\n\(body)\n```\n"
            let document = try await ParseEngine().parse(source, revision: 1)
            let results = QuickLookD2Native.render(
                document: document, sourceText: source, generation: 1,
                publishDeadline: ProcessInfo.processInfo.systemUptime + 10,
                onAccepted: { _ in Issue.record("Rejected D2 fence published a snapshot") }
            )
            #expect(results.isEmpty)
            let html = ExportService.renderPassiveMarkdownFragment(source)
            #expect(html.contains(body))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func completedDiagramsSurviveALaterInvalidFence() async throws {
        let source = "```d2\na -> b\n```\n\n```d2\nx -> y\n```\n\n```d2\na: {\n```\n"
        let document = try await ParseEngine().parse(source, revision: 1)
        var publishedCounts: [Int] = []
        let results = QuickLookD2Native.render(
            document: document, sourceText: source, generation: 1,
            publishDeadline: ProcessInfo.processInfo.systemUptime + 10,
            onAccepted: { publishedCounts.append($0.count) }
        )
        #expect(publishedCounts == [1, 2])
        let contributions = results.compactMap { result -> ExportDerivedContribution? in
            guard let content = result.content, case let .html(svg) = content.representation else { return nil }
            return ExportDerivedContribution(
                sourceRange: content.sourceRange, placement: .block, html: svg, sourceGeneration: 1
            )
        }
        let html = ExportService.renderPassiveMarkdownFragment(
            source, contributions: contributions, sourceGeneration: 1
        )
        // Each D2 diagram has an outer and an inner SVG element.
        #expect(html.components(separatedBy: "<svg").count == 5)
        #expect(!html.contains("a -&gt; b"))
        #expect(!html.contains("x -&gt; y"))
        #expect(html.contains("a: {"))
        #expect(!html.contains("```d2"))
    }

    @Test func dormantRuleRemovalDoesNotAlterDiagramText() throws {
        let rule = ".sketch-overlay-N1{fill:url(#streaks-darker-d2-123);mix-blend-mode:lighten}"
        let svg = "<svg viewBox=\"0 0 100 20\"><style type=\"text/css\">\(rule)</style>"
            + "<text>\(rule)</text></svg>"
        let admitted = try #require(QuickLookD2Native.admittedSVG(svg))
        #expect(admitted.components(separatedBy: rule).count == 2)
        #expect(admitted.contains("<style type=\"text/css\"></style>"))
        #expect(admitted.contains("<text>\(rule)</text>"))
    }
}
