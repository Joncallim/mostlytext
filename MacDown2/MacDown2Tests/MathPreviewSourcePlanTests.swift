import Foundation
@testable import MacDown2
import MarkdownEngine
import Math
import MathRendering
import Preview
import Testing

@MainActor
struct MathPreviewSourcePlanTests {
    private func request(_ source: String) async throws -> MathPreviewSourceRequest {
        let document = try await ParseEngine().parse(source, revision: 1)
        let analysis = try MathAnalysis.analyze(source: source, document: document,
                                                sourceIdentity: .init(rawValue: UUID()), maximumSpanCount: 512)
        let evaluation = try MathEvaluation.evaluate(
            analysis: analysis,
            limits: MathProcessingPolicy.standard.bodyLimits
        )
        return try .init(source: source, document: document, blocks: PreviewBlock.blocks(from: document, text: source),
                         evaluation: evaluation, presentation: MathPresentationPlan(
                             evaluation: evaluation,
                             document: document
                         ))
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func actualAuthoredBlocksReceiveOnlyTheirOwnRepairedReferenceInput(_ ending: String) async throws {
        let source = "> - [$x$][]\n\n[$x$]: /right \"title\"\n\n[other](/else)".replacingOccurrences(
            of: "\n",
            with: ending
        )
        let request = try await request(source)
        let plan = try await MathPreviewSourcePlanner.prepare(request)
        let block = try #require(request.blocks.first)
        guard case let .parsed(input)? = plan.blocks[block.id] else {
            Issue.record("Expected a proven original block input")
            return
        }
        #expect(input.source.utf8.elementsEqual(block.source.utf8))
        #expect(plan.drawableEntries.map(\.equation.rendererExpression) == ["x"])
        let replay = try await ParseEngine().parse(input.rewritten, revision: 2)
        #expect(replay.sourceFacts?.links.map(\.destination) == ["/right"])
        #expect(replay.sourceFacts?.links.map(\.title) == ["title"])
        #expect(plan.locations.first?.value.range == request.evaluation.entries.first?.equation.syntax.fullRange)
    }

    @Test func generatedMatchingTextCannotAcquireAuthoredMathAuthority() async throws {
        let source = "$x$"
        let original = try await request(source)
        let generated = PreviewBlock(kind: .paragraph, source: source, lineRange: 1 ... 1)
        let request = MathPreviewSourceRequest(source: source, document: original.document, blocks: [generated],
                                               evaluation: original.evaluation, presentation: original.presentation)
        let plan = try await MathPreviewSourcePlanner.prepare(request)
        #expect(plan.blocks[generated.id] == nil)
        #expect(plan.drawableEntries.isEmpty)
    }

    @Test func definitionsAndMarkersMustFitTogetherBeforeNativeParsing() async throws {
        let source = "[key]: /" + String(repeating: "q", count: 65500) + "\n\n[$x$][key]"
        let request = try await request(source)
        let plan = try await MathPreviewSourcePlanner.prepare(request)
        let block = try #require(request.blocks.first)
        #expect(!block.isOversize)
        #expect(request.evaluation.entries.count == 1)
        guard case .literal? = plan.blocks[block.id] else {
            Issue.record("Expanded prefix/marker overflow must retain authored text")
            return
        }
        #expect(plan.drawableEntries.isEmpty)
        #expect(plan.notices.first?.kind == .resourceLimit)
    }

    @Test func anOriginSlicedThroughASurrogateCannotBeRepairedIntoSourceAuthority() async throws {
        let source = "😀 $x$"
        let original = try await request(source)
        let block = try #require(original.blocks.first)
        let anchor = try #require(block.sourceAnchor?.slice(1 ..< source.utf16.count))
        let brokenText = (source as NSString).substring(from: 1)
        let broken = PreviewBlock(
            kind: block.kind,
            source: brokenText,
            lineRange: block.lineRange,
            sourceAnchor: anchor
        )
        let request = MathPreviewSourceRequest(source: source, document: original.document, blocks: [broken],
                                               evaluation: original.evaluation, presentation: original.presentation)
        let plan = try await MathPreviewSourcePlanner.prepare(request)
        guard case .literal? = plan.blocks[broken.id] else {
            Issue.record("An interior original UTF-16 endpoint cannot authorize native substitutions")
            return
        }
        #expect(plan.drawableEntries.isEmpty)
    }
}

extension MathPreviewSourcePlanTests {
    @Test func cumulativeReferenceReplayLeavesSourceIntactAndAllowsLaterSmallBlocks() async throws {
        let repeated = String(repeating: "[a][r]\n\n", count: 300)
        let source = "[r]:" + String(repeating: " ", count: 4096) + "x\n\n[s]: /small\n\n"
            + repeated + "[$x$][r]\n\n[b][s]\n\nplain"
        let request = try await request(source)
        try #require(request.document.sourceFacts?.links.count == 302)
        try #require(request.blocks.count == 303)
        let plan = try await MathPreviewSourcePlanner.prepare(request)
        var replayBytes = 0
        var literal = 0
        for block in request.blocks.prefix(300) {
            switch plan.blocks[block.id] {
            case let .parsed(input):
                replayBytes += input.rewritten.utf8.count - block.source.utf8.count
                #expect(input.source.utf8.elementsEqual(block.source.utf8))
            case .literal:
                literal += 1
                #expect(block.source.contains("[a][r]"))
            case nil: Issue.record("Lost an authored paragraph")
            }
        }
        #expect(replayBytes > 0 && replayBytes <= 1_048_576)
        #expect(literal > 0)
        guard case .literal? = plan.blocks[request.blocks[300].id] else {
            Issue.record("The equation cannot use an over-budget prefix")
            return
        }
        #expect(plan.drawableEntries.isEmpty)
        #expect(plan.notices.first?.kind == .resourceLimit)
        for block in request.blocks.suffix(2) {
            guard case let .parsed(input)? = plan.blocks[block.id] else {
                Issue.record("An expensive definition should not disable later small paragraphs")
                continue
            }
            #expect(input.source.utf8.elementsEqual(block.source.utf8))
            if block.source.contains("[b][s]") {
                #expect(input.rewritten.contains("/small"))
            }
        }
    }
}

extension MathPreviewSourcePlanTests {
    @Test func failedExpandedInputsCannotReplayTheSameLargeDefinitionWithoutLimit() async throws {
        // Each definition alone fits. Its short body takes it over the per-block limit.
        let padded = "[r]:" + String(repeating: " ", count: 65526) + "x\n\n"
        let medium = "[m]:" + String(repeating: " ", count: 4096) + "y\n\n"
        let source = padded + medium + "[s]: /small\n\n"
            + String(repeating: "[a][r]\n\n", count: 17) + "[b][m]\n\n[c][s]\n\nplain"
        let request = try await request(source)
        try #require(request.document.sourceFacts?.links.count == 19 && request.blocks.count == 20)
        let plan = try await MathPreviewSourcePlanner.prepare(request)
        for block in request.blocks.prefix(18) {
            guard case .literal? = plan.blocks[block.id] else {
                Issue.record("Materialized definitions count even when the combined input cannot be parsed")
                return
            }
        }
        for block in request.blocks.suffix(2) {
            guard case let .parsed(input)? = plan.blocks[block.id] else {
                Issue.record("The remaining space still fits an independent short definition")
                return
            }
            #expect(input.source.utf8.elementsEqual(block.source.utf8))
        }
    }
}
