import AppKit
import EditorCore
import Foundation
@testable import MacDown2
import Preview
import SwiftUI
import Testing
import Workspace

@MainActor
struct OversizePreviewLayoutTests {
    private static let groupRows = 862

    enum Ending: CaseIterable, Sendable {
        case ordinary, exactFit, omission, zeroWidthSpaces, repeatedOmissions
    }

    @Test(.timeLimit(.minutes(1)), arguments: Ending.allCases)
    func firstDisplayAndBothLandings(ending: Ending) async throws {
        let source = paragraph(ending: ending)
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
        let additionalPieces = switch ending {
        case .ordinary: 0
        case .repeatedOmissions: 6
        default: 2
        }
        #expect(probe.realizedLiteralPieceCount <= 4 + additionalPieces)
        try await checkEnds(of: source, in: mounted, editor: editor, revised: false)
        #expect(editor.text.utf8.elementsEqual(source.utf8))

        try await editAndCheck(source, in: mounted, editor: editor, checkResize: ending == .repeatedOmissions)
    }

    private func editAndCheck(
        _ source: String, in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, checkResize: Bool
    ) async throws {
        let controller = mounted.fixture.controller
        let id = mounted.fixture.tabID
        let parser = controller.parseStore.session(for: id.uuidString)
        let previousRevision = try #require(parser.document).revision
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
        if checkResize {
            try await checkEnds(of: source, in: mounted, editor: editor, revised: false)
            #expect(parser.document?.revision == previousRevision)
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

    private func paragraph(ending: Ending) -> String {
        // Twelve tall pieces followed by a one-line remainder. With the
        // extra line, one character either fits exactly or needs the
        // omission notice. Both occupy only one line above Silver meadow.
        let group = Self.groupRows
        var rows = Array(repeating: "ordinary paragraph", count: 12 * group - 1)
        rows[11 * group - 2] = "Crossing the river"
        rows[11 * group - 1] = "Reaching the shore"
        rows[12 * group - 2] = "Golden yellow bird"
        let body = rows.joined(separator: "\n") + "\n"
        let cluster = "e" + String(repeating: "\u{0301}", count: ending == .exactFit ? 16383 : 16384)
        let padding = ending == .zeroWidthSpaces ? String(repeating: "\u{200B}", count: 8192) : ""
        // Three omission lines leave seven short pieces. Reaching the
        // preceding full piece needs both expansions, from two to four
        // pieces, then four to eight.
        let lines = String(repeating: cluster + "\n", count: ending == .repeatedOmissions ? 3 : 1)
        let extra = ending == .ordinary ? "" : lines + padding + "Silver meadow\n"
        return "## Orchard Index\n\nAmber basket\n" + body + "Copper garden\n" + extra + "\n## Harbour Marker\n"
    }

    private func checkEnds(
        of source: String, in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, revised: Bool
    ) async throws {
        let ends = [
            (1, "Harbour Marker", "Copper garden", "Violet garden"),
            (0, "Orchard Index", "Amber basket", "River basket"),
        ]
        let checksRemainder = source.contains("Silver meadow")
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
                return shows(expected, with: heading, excluding: excluded, in: scroll,
                             checkRemainder: index == 1 && checksRemainder)
            }
            if index == 1, !revised {
                let scroll = try #require(LargeMarkdownPreviewAppTests.previewScrollIfPresent(
                    in: mounted,
                    editor: editor
                ))
                try await checkInterior(of: scroll, in: mounted)
            }
        }
    }

    private func checkInterior(of scroll: NSScrollView, in mounted: HeadingNativeHarness.Mounted) async throws {
        // The lazy prefix can change its estimated height by several screens.
        // The break is one complete group of short rows before the final few lines.
        let rows = Array(repeating: "ordinary paragraph", count: Self.groupRows).joined(separator: "\n")
        let sample = Text(verbatim: rows).font(.system(.body, design: .monospaced)).fixedSize()
        let groupHeight = NSHostingView(rootView: sample).fittingSize.height
        let document = try #require(scroll.documentView)
        let clip = scroll.contentView
        try #require(groupHeight > clip.bounds.height && groupHeight < document.bounds.height)
        func position(from bottom: CGFloat) {
            // Leave space for the short remainder and the last heading.
            let origin = bottom - groupHeight - clip.bounds.height * 0.75
            clip.scroll(to: NSPoint(x: 0, y: origin))
            scroll.reflectScrolledClipView(clip)
        }
        let initialHeight = document.bounds.height
        position(from: initialHeight)
        var adjusted = false
        try await HeadingNativeHarness.wait(in: mounted, stage: "inside literal") {
            // Entering the lazy prefix can itself revise its extent. Adjust
            // once for that measurement, never because recognition failed.
            if !adjusted, abs(document.bounds.height - initialHeight) > 1 {
                adjusted = true
                position(from: document.bounds.height)
                return false
            }
            return HeadingNativeHarness.renderedViewportTextFrame("Crossing", in: scroll) { lines in
                lines.joined(separator: " ").contains("Crossing the river Reaching the shore")
            } != nil
        }
    }

    private func shows(
        _ line: String, with heading: String, excluding old: String, in scroll: NSScrollView,
        checkRemainder: Bool = false
    ) -> Bool {
        // Vision can return separate word boxes for one visible line.
        // Require the entire phrase in order in a single clipped drawing.
        HeadingNativeHarness.renderedViewportTextFrame(heading, in: scroll) { lines in
            let text = lines.joined(separator: " ")
            let marker = heading == "Harbour Marker" ? "Golden yellow bird " + line : line
            return text.contains(marker) && !text.contains(old) && (!checkRemainder || text.contains("Silver meadow"))
        } != nil
    }
}
