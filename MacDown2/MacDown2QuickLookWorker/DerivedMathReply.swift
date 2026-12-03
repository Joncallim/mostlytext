import Contributions
import DiagramRendering
import Diagrams
import DiagramsGraphviz
import ExportService
import Foundation
import MarkdownEngine
import Math
import MathRendering
import OSLog
import QuickLookD2Native
import QuickLookSource

private let derivedLogger = Logger(subsystem: "app.mostlytext.quicklook.worker", category: "derived")

/// Selected-source formatted Markdown, math, Graphviz, D2 and Mermaid. The parent
/// already owns an escaped source fallback; each accepted snapshot is complete
/// before a later renderer runs.
@MainActor
enum DerivedMathReply {
    /// Complete snapshots stay independent of which renderer completes first.
    @MainActor
    private final class Snapshots {
        enum Kind: CaseIterable { case math, graphviz, d2, mermaid }

        let source: String
        let deadline: Double
        let onSnapshot: @MainActor (Data) -> Bool
        private var results: [Kind: [ContributionResult]] = [:]

        init(source: String, deadline: Double, onSnapshot: @escaping @MainActor (Data) -> Bool) {
            self.source = source
            self.deadline = deadline
            self.onSnapshot = onSnapshot
        }

        func accept(_ accepted: [ContributionResult], for kind: Kind) {
            guard !accepted.isEmpty, ProcessInfo.processInfo.systemUptime < deadline else { return }
            results[kind] = accepted
            let completed = Kind.allCases.flatMap { results[$0] ?? [] }
            DerivedMathReply.publishSnapshot(source: source, results: completed, onSnapshot: onSnapshot)
        }
    }

    static func render(
        _ source: String, publishDeadline: Double, onSnapshot: @escaping @MainActor (Data) -> Bool
    ) async {
        // The source-only snapshot is already marked. Preserve ordinary GFM
        // when it completes, even for files with no technical content.
        if let gfm = QuickLookSourceFallback.renderedReplyHTML(
            forSource: source, contributions: [], sourceGeneration: 1
        ) {
            _ = onSnapshot(gfm)
        }
        guard source.contains("$") || source.contains("```") || source.contains("~~~"),
              ProcessInfo.processInfo.systemUptime < publishDeadline else { return }
        do {
            let document = try await ParseEngine().parse(source, revision: 1)
            let fences = MermaidFenceScanner.scan(document, sourceText: source)
            let snapshots = Snapshots(source: source, deadline: publishDeadline, onSnapshot: onSnapshot)
            async let mermaid: Void = renderMermaid(fences, publishDeadline: publishDeadline, snapshots: snapshots)
            if !fences.isEmpty { await Task.yield() }
            if source.contains("$") {
                do {
                    let context = ExportMathRenderContext(
                        foregroundRed: 0.1, foregroundGreen: 0.1, foregroundBlue: 0.1,
                        pixelScale: MathImageRenderer.standardScale
                    )
                    let contributor = SharedMathContribution(context: context) { body, style, context in
                        try await MainActor.run {
                            try MathImageRenderer.render(body: body, style: style, context: context)
                        }
                    }
                    let math = try await contributor.run(document: document, sourceText: source, sourceGeneration: 1)
                    snapshots.accept(math, for: .math)
                } catch {
                    // A failed equation keeps its source but must not suppress a valid diagram.
                    derivedLogger.error("Static math unavailable; preserving equation source")
                }
            }
            renderNativeDiagrams(document, source: source, publishDeadline: publishDeadline, snapshots: snapshots)
            await mermaid
        } catch {
            return
        }
    }

    private static func renderNativeDiagrams(
        _ document: MarkdownDocument, source: String, publishDeadline: Double, snapshots: Snapshots
    ) {
        _ = QuickLookGraphvizJSC.render(
            document: document, sourceText: source, generation: 1, publishDeadline: publishDeadline,
            onAccepted: { snapshots.accept($0, for: .graphviz) }
        )
        _ = QuickLookD2Native.render(
            document: document, sourceText: source, generation: 1, publishDeadline: publishDeadline,
            onAccepted: { snapshots.accept($0, for: .d2) }
        )
    }

    private static func renderMermaid(
        _ fences: [MermaidFence], publishDeadline: Double, snapshots: Snapshots
    ) async {
        let remaining = publishDeadline - ProcessInfo.processInfo.systemUptime
        if !fences.isEmpty { derivedLogger.notice("Mermaid phase entry, seconds remaining: \(remaining)") }
        guard !fences.isEmpty, remaining > 0.25 else { return }
        // This renderer never has a window and its disposable child already
        // owns a hard publication deadline.
        let renderer = MermaidWebRenderer(
            poolSize: 1, timeout: .seconds(2), includeRaster: false, runsWithoutWindowThrottling: true
        )
        var results: [ContributionResult] = []
        for fence in fences {
            guard ProcessInfo.processInfo.systemUptime < publishDeadline - 0.25 else { break }
            do {
                let diagram = try await renderer.render(fence, context: .neutralLight)
                derivedLogger.notice("Mermaid vector received")
                results.append(ContributionResult(
                    contributionID: "mermaid",
                    content: ContributionContent(
                        sourceRange: fence.sourceRange, placement: .block,
                        representation: .html(diagram.svg)
                    ),
                    sourceGeneration: 1
                ))
                snapshots.accept(results, for: .mermaid)
            } catch {
                derivedLogger.error("Static Mermaid unavailable; preserving source: \(String(describing: error))")
            }
        }
        await renderer.shutdown()
    }

    private static func publishSnapshot(
        source: String, results: [ContributionResult], onSnapshot: @MainActor (Data) -> Bool
    ) {
        let items = results.compactMap(adapt)
        guard !items.isEmpty else { return }
        guard let html = QuickLookSourceFallback.renderedReplyHTML(
            forSource: source, contributions: items, sourceGeneration: 1
        ) else {
            derivedLogger.notice("Passive composition refused; previous snapshot retained")
            return
        }
        guard onSnapshot(html) else {
            derivedLogger.notice("Derived reply exceeds publication budget; previous snapshot retained")
            return
        }
        let hasSVG = html.range(of: Data("<svg".utf8)) != nil
        derivedLogger.notice("Derived reply bytes: \(html.count), SVG present: \(hasSVG)")
    }

    private static func adapt(_ result: ContributionResult) -> ExportDerivedContribution? {
        guard let content = result.content else { return nil }
        let html: String
        switch content.representation {
        case let .html(fragment): html = fragment
        case .markdown: return nil
        }
        let placement: ExportDerivedPlacement = content.placement == .inline ? .inline : .block
        let diagnostics = result.diagnostics.map { item in
            ExportDiagnostic(
                severity: item.severity == .error ? .error : .warning,
                message: item.message, sourceRange: item.sourceRange,
                sourceID: item.sourceID, sourceOffset: item.sourceOffset,
                code: item.code, preventsPublication: item.preventsPublication
            )
        }
        return ExportDerivedContribution(
            sourceRange: content.sourceRange, placement: placement,
            html: html, sourceGeneration: result.sourceGeneration,
            diagnostics: diagnostics
        )
    }
}
