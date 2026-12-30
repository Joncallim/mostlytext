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
        // Twelve tall pieces, then just the trailing marker. A poor height
        // estimate can leave that short final piece outside the clip.
        let body = String(repeating: "ordinary paragraph\n", count: 12 * 862 - 1)
        let source = "## Orchard Index\n\nAmber basket\n" + body + "Copper garden\n\n## Harbour Marker\n"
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
        try await HeadingNativeHarness.wait(in: mounted, stage: "first literal piece") {
            guard let scroll = LargeMarkdownPreviewAppTests.previewScrollIfPresent(in: mounted, editor: editor)
            else { return false }
            return probe.realizedLiteralPieceCount > 0 &&
                shows("Amber basket", with: "Orchard Index", excluding: "River basket", in: scroll)
        }
        // A full 16 Ki-unit piece spans many screens. Leave room for prefetch.
        #expect(probe.realizedLiteralPieceCount <= 4)
        try await checkEnds(of: source, in: mounted, editor: editor, revised: false)
        #expect(editor.text.utf8.elementsEqual(source.utf8))

        let revised = source.replacingOccurrences(of: "Amber", with: "River")
            .replacingOccurrences(of: "Copper", with: "Violet")
        #expect(revised.utf8.count == source.utf8.count)
        // Change the width and edit through the mounted editor. An out-of-band
        // model update in Preview Only leaves a detached, older text system.
        mounted.window.setContentSize(.init(width: 880, height: 540))
        controller.model.tabStore.setPreviewLayout(.defaultMode, for: id)
        try await HeadingNativeHarness.wait(in: mounted, stage: "split before replacing") {
            editor.textView.window === mounted.window && editor.canApplyCommandEdit
        }
        for (original, updated) in [("Copper", "Violet"), ("Amber", "River")] {
            let range = (editor.text as NSString).range(of: original, options: .literal)
            try #require(range.location != NSNotFound)
            editor.textView.insertText(updated, replacementRange: range)
        }
        try #require(editor.text.utf8.elementsEqual(revised.utf8))
        try await HeadingNativeHarness.wait(in: mounted, stage: "replace same length") {
            parser.publishedText == revised && !parser.isParsing
        }
        try await checkEnds(of: revised, in: mounted, editor: editor, revised: true)
        #expect(controller.model.activeDocument?.text.utf8.elementsEqual(revised.utf8) == true)
    }

    private func checkEnds(
        of source: String, in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, revised: Bool
    ) async throws {
        let ends = [
            (1, "Harbour Marker", "Copper garden", "Violet garden"),
            (0, "Orchard Index", "Amber basket", "River basket"),
        ]
        for (index, heading, original, replacement) in ends {
            let start = ContinuousClock.now
            mounted.fixture.controller.outlineController.activate(index)
            let selection = (source as NSString).range(of: "## " + heading, options: .literal)
            let expected = revised ? replacement : original
            let excluded = revised ? original : replacement
            try await HeadingNativeHarness.wait(in: mounted, stage: expected) {
                // Check the landing after the Outline animation and scroll-echo window.
                guard start.duration(to: .now) >= .milliseconds(500),
                      editor.selectedRange.location == selection.location,
                      let scroll = LargeMarkdownPreviewAppTests.previewScrollIfPresent(in: mounted, editor: editor)
                else { return false }
                return shows(expected, with: heading, excluding: excluded, in: scroll)
            }
        }
    }

    private func shows(
        _ line: String, with heading: String, excluding old: String, in scroll: NSScrollView
    ) -> Bool {
        HeadingNativeHarness.renderedViewportTextFrame(line, in: scroll) { lines in
            lines.contains { $0.contains(heading) } && !lines.contains { $0.contains(old) }
        } != nil
    }
}
