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
    static func render(
        _ source: String, publishDeadline: Double, onSnapshot: @MainActor (Data) -> Bool
    ) async {
        // The source-only snapshot is already marked. Preserve ordinary GFM
        // when it completes, even for files with no technical content.
        guard let initial = try? await PassiveMarkdownDocument(source: source) else { return }
        if let gfm = QuickLookSourceFallback.renderedReplyHTML(
            for: initial, contributions: [], sourceGeneration: 1
        ) {
            _ = onSnapshot(gfm)
        }
        let body = initial.parsed?.body ?? source
        guard body.contains("$") || body.contains("```") || body.contains("~~~"),
              ProcessInfo.processInfo.systemUptime < publishDeadline else { return }
        do {
            let prepared = if initial.parsed == nil {
                try await PassiveMarkdownDocument(source: source, forContributions: true)
            } else {
                initial
            }
            guard let document = prepared.parsed else { return }
            let mermaid = MermaidFenceScanner.scan(document, sourceText: source)
            // Only the trusted page load may overlap earlier snapshots.
            // Ordered evaluation still starts after Graphviz and D2.
            async let harness = prepareMermaid(mermaid, publishDeadline: publishDeadline)
            let mathResults = body.contains("$") ? await renderMath(document, source: source) : []
            if !mathResults.isEmpty {
                // Publish a complete math snapshot before synchronous Graphviz work.
                // A killed child may still return this immutable snapshot.
                publishSnapshot(prepared: prepared, results: mathResults, onSnapshot: onSnapshot)
            }
            let priorResults = renderOtherDiagrams(
                document: document, prepared: prepared, mathResults: mathResults,
                publishDeadline: publishDeadline, onSnapshot: onSnapshot
            )
            if let batch = await harness {
                await renderMermaid(
                    batch, prepared: prepared, priorResults: priorResults,
                    publishDeadline: publishDeadline, onSnapshot: onSnapshot
                )
            }
        } catch {
            return
        }
    }

    private static func renderMath(_ document: MarkdownDocument, source: String) async -> [ContributionResult] {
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
            return try await contributor.run(document: document, sourceText: source, sourceGeneration: 1)
        } catch {
            // A failed equation keeps its source but must not suppress a valid diagram.
            derivedLogger.error("Static math unavailable; preserving equation source")
            return []
        }
    }

    private static func renderOtherDiagrams(
        document: MarkdownDocument, prepared: PassiveMarkdownDocument, mathResults: [ContributionResult],
        publishDeadline: Double, onSnapshot: @MainActor (Data) -> Bool
    ) -> [ContributionResult] {
        let source = prepared.source
        var graphvizResults: [ContributionResult] = []
        if !GraphvizFenceScanner.scan(document, sourceText: source).isEmpty {
            graphvizResults = QuickLookGraphvizJSC.render(
                document: document, sourceText: source, generation: 1, publishDeadline: publishDeadline,
                onAccepted: { diagrams in
                    publishSnapshot(prepared: prepared, results: mathResults + diagrams, onSnapshot: onSnapshot)
                }
            )
        }
        let completedBeforeD2 = mathResults + graphvizResults
        let d2Results = QuickLookD2Native.render(
            document: document, sourceText: source, generation: 1, publishDeadline: publishDeadline,
            onAccepted: { diagrams in
                publishSnapshot(prepared: prepared, results: completedBeforeD2 + diagrams, onSnapshot: onSnapshot)
            }
        )
        return completedBeforeD2 + d2Results
    }

    private struct MermaidBatch {
        let renderer: MermaidWebRenderer
        let fences: ArraySlice<MermaidFence>
    }

    private static func prepareMermaid(
        _ fences: [MermaidFence], publishDeadline: Double
    ) async -> MermaidBatch? {
        guard !fences.isEmpty, ProcessInfo.processInfo.systemUptime < publishDeadline - 0.25 else { return nil }
        let renderer = MermaidWebRenderer(
            poolSize: 1, timeout: .seconds(2), includeRaster: false, runsWithoutWindowThrottling: true
        )
        let ready = await renderer.prepareBatch(fences)
        guard !ready.isEmpty else {
            await renderer.shutdown()
            return nil
        }
        return MermaidBatch(renderer: renderer, fences: ready)
    }

    private static func renderMermaid(
        _ batch: MermaidBatch, prepared: PassiveMarkdownDocument,
        priorResults: [ContributionResult], publishDeadline: Double, onSnapshot: @MainActor (Data) -> Bool
    ) async {
        var results: [ContributionResult] = []
        for fence in batch.fences {
            guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < publishDeadline - 0.25 else { break }
            do {
                let diagram = try await batch.renderer.render(fence, context: .neutralLight)
                results.append(ContributionResult(
                    contributionID: "mermaid",
                    content: ContributionContent(
                        sourceRange: fence.sourceRange, placement: .block,
                        representation: .html(diagram.svg)
                    ),
                    sourceGeneration: 1
                ))
                publishSnapshot(prepared: prepared, results: priorResults + results, onSnapshot: onSnapshot)
            } catch {
                derivedLogger.error("Static Mermaid unavailable; preserving source: \(String(describing: error))")
            }
        }
        await batch.renderer.shutdown()
    }

    private static func publishSnapshot(
        prepared: PassiveMarkdownDocument, results: [ContributionResult], onSnapshot: @MainActor (Data) -> Bool
    ) {
        let items = results.compactMap(adapt)
        guard !items.isEmpty else { return }
        guard let html = QuickLookSourceFallback.renderedReplyHTML(
            for: prepared, contributions: items, sourceGeneration: 1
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
