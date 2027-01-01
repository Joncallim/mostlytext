import Contributions
import D2NativeQuickLook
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
        let results = QuickLookD2Native.resolve(
            document: document, sourceText: source, generation: 1,
            publishDeadline: ProcessInfo.processInfo.systemUptime + 10, load: { MostlyTextD2Render },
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
            let results = QuickLookD2Native.resolve(
                document: document, sourceText: source, generation: 1,
                publishDeadline: ProcessInfo.processInfo.systemUptime + 10, load: { MostlyTextD2Render },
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
        let results = QuickLookD2Native.resolve(
            document: document, sourceText: source, generation: 1,
            publishDeadline: ProcessInfo.processInfo.systemUptime + 10, load: { MostlyTextD2Render },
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

    @Test(.timeLimit(.minutes(1)))
    func onlyAnAdmittedFenceCanStartTheNativeRuntime() async throws {
        let oversized = String(repeating: "a", count: 65537)
        for body in ["plain", "```d2\n\(oversized)\n```", "```d2\na -> b\n```"] {
            let document = try await ParseEngine().parse(body, revision: 1)
            var loads = 0
            var time = 0.0
            func render() -> [ContributionResult] {
                QuickLookD2Native.resolve(
                    document: document, sourceText: body, generation: 1, publishDeadline: 1,
                    load: {
                        loads += 1
                        time = 0.75
                        return { _, _, _, _ in
                            Issue.record("An expired load called D2")
                            return 1
                        }
                    }, now: { time },
                    onAccepted: { _ in Issue.record("Published an unavailable or expired result") }
                )
            }
            #expect(render().isEmpty)
            time = 0.75
            #expect(render().isEmpty)
            #expect(loads == (body.contains("a -> b") ? 1 : 0))
        }
    }

    @Test func unavailableImageAndLateResultKeepTheFallback() async throws {
        let body = "```d2\na -> b\n```"
        let document = try await ParseEngine().parse(body, revision: 1)
        for available in [true, false] {
            var observations = 0
            let results = QuickLookD2Native.resolve(
                document: document, sourceText: body, generation: 1, publishDeadline: 1,
                load: { available ? MostlyTextD2Render : nil },
                now: {
                    observations += 1
                    return observations < 3 ? 0 : 0.75
                },
                onAccepted: { _ in Issue.record("Published a missing or late result") }
            )
            #expect(results.isEmpty)
            #expect(observations == (available ? 3 : 1))
        }
    }

    @Test func bindingRequiresTheCanonicalNestedImage() throws {
        let files = FileManager.default
        let worker = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let framework = worker.appendingPathComponent("Contents/Frameworks/MostlyTextQuickLookD2.framework")
        let directory = framework.appendingPathComponent("Versions/A")
        let image = directory.appendingPathComponent("MostlyTextQuickLookD2")
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: worker) }
        #expect(EmbeddedD2.executable(in: worker) == nil)
        try Data("identity".utf8).write(to: image)
        #expect(EmbeddedD2.executable(in: worker)?.path == image.resolvingSymlinksInPath().path)
        let outside = worker.appendingPathComponent("Redirect")
        try files.moveItem(at: directory, to: outside)
        try files.createSymbolicLink(at: directory, withDestinationURL: outside)
        #expect(EmbeddedD2.executable(in: worker) == nil)
    }
}
