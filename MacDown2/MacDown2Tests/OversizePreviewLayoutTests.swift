import AppKit
import EditorCore
import Foundation
@testable import MacDown2
import Preview
import Testing
import Workspace

@MainActor
struct OversizePreviewLayoutTests {
    @Test(.timeLimit(.minutes(1)))
    func firstDisplayDoesNotRealizeTheWholeLiteralAndBothHeadingsRemainReachable() async throws {
        let body = String(repeating: "ordinary paragraph\n", count: 12000)
        let source = "## Orchard Index\n\n" + body + "\n## Harbour Marker\n"
        let mounted = try await HeadingNativeHarness.mount(source: source, layout: .editorOnly, sidebarVisible: false)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let controller = mounted.fixture.controller
        let id = mounted.fixture.tabID
        let parser = controller.parseStore.session(for: id.uuidString)
        try await HeadingNativeHarness.wait(in: mounted, stage: "oversize source") {
            parser.document != nil && parser.publishedText == source && !parser.isParsing
        }
        let document = try #require(parser.document)
        let editor = try #require(controller.editorStore.existingSystem(for: id.uuidString))
        let probe = PreviewPagingProbe.shared
        probe.begin(sourceIdentity: "\(document.revision):\(document.sourceSHA256 ?? "unbound")")
        defer { probe.stop() }

        controller.model.tabStore.setPreviewLayout(.previewOnly, for: id)
        try await HeadingNativeHarness.wait(in: mounted, stage: "oversize first screen") {
            guard let scroll = LargeMarkdownPreviewAppTests.previewScrollIfPresent(in: mounted, editor: editor)
            else { return false }
            return probe.realizedLiteralPieceCount > 0 &&
                HeadingNativeHarness.renderedViewportTextFrame("Orchard Index", in: scroll) != nil
        }
        // This paragraph fills fourteen 16 Ki-unit pieces. Even one full
        // piece spans many screens. Leave room for prefetch on either side.
        #expect(probe.realizedLiteralPieceCount <= 4)
        let scroll = try #require(LargeMarkdownPreviewAppTests.previewScrollIfPresent(in: mounted, editor: editor))
        for (index, heading) in [(1, "Harbour Marker"), (0, "Orchard Index")] {
            controller.outlineController.activate(index)
            let selection = (source as NSString).range(of: "## " + heading, options: .literal)
            try await HeadingNativeHarness.wait(in: mounted, stage: heading) {
                editor.selectedRange.location == selection.location &&
                    HeadingNativeHarness.renderedViewportTextFrame(heading, in: scroll) != nil
            }
        }
        #expect(editor.text.utf8.elementsEqual(source.utf8))
    }
}
