import AppKit
import CryptoKit
import EditorCore
import Foundation
@testable import MacDown2
import Preview
import Testing
import Workspace

/// Source-equivalent to the private 1 MiB acceptance case in size and block
/// shape. The generated corpus is public and has its own recorded digest.
@MainActor
struct LargeMarkdownPreviewAppTests {
    @Test(.timeLimit(.minutes(2)))
    func fullSizeEditorOnlyDocumentActivatesActualPreviewContent() async throws {
        let source = Self.source()
        let sha256 = Self.verifiedDigest(of: source)

        let mounted = try await HeadingNativeHarness.mount(source: source, layout: .editorOnly, sidebarVisible: false)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let identity = mounted.fixture.tabID.uuidString
        let parse = mounted.fixture.controller.parseStore.session(for: identity)
        try await wait(upTo: 15, in: mounted) {
            parse.document != nil && parse.publishedText == source && !parse.isParsing
        }
        let parsedBlocks = try #require(parse.document?.blocks.count)
        #expect(parsedBlocks == 24962)
        let parsed = try #require(parse.document)
        #expect(parsed.headings.count == 12481)
        Self.checkHiddenOutline(in: mounted)
        let sourceIdentity = "\(parsed.revision):\(parsed.sourceSHA256 ?? "unbound")"
        PreviewPagingProbe.shared.begin(sourceIdentity: sourceIdentity)
        defer { PreviewPagingProbe.shared.stop() }
        let system = try #require(mounted.fixture.controller.editorStore.existingSystem(for: identity))

        let start = ProcessInfo.processInfo.systemUptime
        mounted.fixture.controller.model.tabStore.setPreviewLayout(.previewOnly, for: mounted.fixture.tabID)
        try await wait(upTo: 10, in: mounted, stage: "first-paged-preview") {
            guard let preview = Self.previewScrollIfPresent(in: mounted, editor: system) else { return false }
            return Self.hasRenderedViewportText("Section 00000", in: preview)
        }
        let firstRecognizedViewportSeconds = ProcessInfo.processInfo.systemUptime - start
        print("large Preview first recognized viewport render after \(firstRecognizedViewportSeconds)s")
        #expect(PreviewPagingProbe.shared.activeBlockCount > 0 && PreviewPagingProbe.shared.peakActiveBlocks <= 512)
        let preview = try await openSidebar(in: mounted, editor: system)
        let farOffset = try await navigateFarAndReturn(in: mounted, source: source, system: system, preview: preview)
        #expect(PreviewPagingProbe.shared.peakActiveBlocks <= 512)
        var edited = source
        let firstWord = try #require(edited.range(of: "ordinary"))
        edited.replaceSubrange(firstWord, with: "verified")
        let editedSource = edited
        let editStart = ProcessInfo.processInfo.systemUptime
        mounted.fixture.controller.model.tabStore.updateActiveDocument { $0.updatingText(editedSource) }
        try await wait(upTo: 10, in: mounted, stage: "visible-edit") {
            parse.publishedText == editedSource &&
                Self.hasRenderedViewportText("verified words to render", in: preview)
        }
        let replacementRecognizedViewportSeconds = ProcessInfo.processInfo.systemUptime - editStart
        #expect(mounted.fixture.controller.model.activeDocument?.text == editedSource)
        #expect(PreviewPagingProbe.shared.peakActiveBlocks <= 512)
        print("large Preview source: \(source.utf8.count) UTF-8 bytes, \((source as NSString).length) UTF-16 units, " +
            "\(parsedBlocks) parsed blocks, sha256 \(sha256); first recognized viewport render " +
            "and overflowing Preview after \(firstRecognizedViewportSeconds)s; far and return offsets " +
            "\(farOffset), \(preview.contentView.bounds.origin.y); " +
            "replacement recognized viewport render \(replacementRecognizedViewportSeconds)s; mounted blocks peak " +
            "\(PreviewPagingProbe.shared.peakActiveBlocks), distinct " +
            "\(PreviewPagingProbe.shared.realizedBlockCount)")
    }

    private static func checkHiddenOutline(in mounted: HeadingNativeHarness.Mounted) {
        #expect(mounted.fixture.controller.model.isSectionExpanded(.outline))
        #expect(tableRowCounts(in: mounted.content).allSatisfy { $0 < MarkdownOutlineRows.pageSize })
    }

    private func openSidebar(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem
    ) async throws -> NSScrollView {
        mounted.fixture.controller.model.sidebarVisible = true
        try await wait(upTo: 10, in: mounted, stage: "expanded-outline") {
            guard let preview = Self.previewScrollIfPresent(in: mounted, editor: editor) else { return false }
            return Self.hasOutlinePage(in: mounted.content, headings: MarkdownOutlineRows.pageSize) &&
                Self.hasRenderedViewportText("Section 00000", in: preview)
        }
        return try #require(Self.previewScrollIfPresent(in: mounted, editor: editor),
                            "The wide, overflowing Preview pane must remain mounted")
    }

    private static func hasOutlinePage(in view: NSView, headings: Int) -> Bool {
        let counts = tableRowCounts(in: view)
        // The section headers and controls also occupy table rows.
        return counts.contains { (headings ... headings + 16).contains($0) } &&
            counts.allSatisfy { $0 <= MarkdownOutlineRows.pageSize + 16 }
    }

    private static func tableRowCounts(in view: NSView) -> [Int] {
        let rows = (view as? NSTableView).map { [$0.numberOfRows] } ?? []
        return rows + view.subviews.flatMap { tableRowCounts(in: $0) }
    }

    nonisolated static func source() -> String {
        var result = String()
        result.reserveCapacity(1_048_576)
        for index in 0 ..< 12480 {
            let number = String(format: "%05d", index)
            result += "## Section \(number)\n\nParagraph for section \(number) with enough ordinary words to render\n\n"
        }
        result += "## Final\n\n" + String(repeating: "x", count: 245) + "\n"
        return result
    }

    private static func verifiedDigest(of source: String) -> String {
        let sha256 = SHA256.hash(data: Data(source.utf8))
            .map { String(format: "%02x", $0) }.joined()
        #expect(source.utf8.count == 1_048_576)
        #expect((source as NSString).length == 1_048_576)
        #expect(sha256 == "ab324bbbd9e042518abac16949cd8258ef3b6ca3b33c1fc2aeea057935216173")
        return sha256
    }

    private func navigateFarAndReturn(
        in mounted: HeadingNativeHarness.Mounted, source: String,
        system: EditorTextSystem, preview: NSScrollView
    ) async throws -> CGFloat {
        let firstOffset = preview.contentView.bounds.origin.y
        mounted.fixture.controller.outlineController.activate(12479)
        let farSelection = (source as NSString).range(of: "## Section 12479", options: .literal)
        try #require(farSelection.location != NSNotFound)
        try await wait(upTo: 10, in: mounted, stage: "far-heading") {
            let finalPageCount = 12481 % MarkdownOutlineRows.pageSize
            return Self.hasOutlinePage(in: mounted.content, headings: finalPageCount) &&
                preview.contentView.bounds.origin.y > firstOffset + 10000 &&
                Self.hasRenderedViewportText("Section 12479", in: preview) &&
                system.selectedRange.location == farSelection.location
        }
        let farOffset = preview.contentView.bounds.origin.y
        mounted.fixture.controller.outlineController.activate(0)
        try await wait(upTo: 10, in: mounted, stage: "return-heading") {
            Self.hasOutlinePage(in: mounted.content, headings: MarkdownOutlineRows.pageSize) &&
                preview.contentView.bounds.origin.y < farOffset - 10000 &&
                Self.hasRenderedViewportText("Section 00000", in: preview)
        }
        return farOffset
    }

    private func wait(
        upTo seconds: TimeInterval,
        in mounted: HeadingNativeHarness.Mounted,
        stage: String = "follow-up",
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < deadline {
            mounted.content.layoutSubtreeIfNeeded()
            mounted.window.displayIfNeeded()
            if condition() {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        let identity = mounted.fixture.tabID.uuidString
        let parse = mounted.fixture.controller.parseStore.existingSession(for: identity)
        let scrolls = HeadingNativeHarness.nodes(in: mounted.content).compactMap { $0 as? NSScrollView }
            .map { "clip=\($0.contentView.bounds.height) content=\($0.documentView?.bounds.height ?? -1)" }
        let labels = HeadingNativeHarness.nodes(in: mounted.content).compactMap { node -> String? in
            guard let accessible = node as? any NSAccessibilityProtocol else { return nil }
            return accessible.accessibilityLabel() ?? accessible.accessibilityValue() as? String
        }.prefix(20).map { String($0.prefix(100)) }
        let editor = mounted.fixture.controller.editorStore.existingSystem(for: identity)
        let preview = editor.flatMap { Self.previewScrollIfPresent(in: mounted, editor: $0) }
        let previewNodes = preview?.documentView.map { HeadingNativeHarness.nodes(in: $0) } ?? []
        let previewLabels = previewNodes.compactMap { node -> String? in
            guard let accessible = node as? any NSAccessibilityProtocol else { return nil }
            let value = accessible.accessibilityLabel() ?? accessible.accessibilityValue() as? String
            return value.map { "\(accessible.accessibilityRole()?.rawValue ?? "nil"):\(String($0.prefix(80)))" }
        }.prefix(20)
        if let preview {
            HeadingNativeHarness.captureVisiblePreview(preview, name: stage)
        }
        var nativeScrolls: [String] = []
        func describeScrolls(_ view: NSView, depth: Int) {
            guard depth < 60 else { return }
            if let scroll = view as? NSScrollView {
                nativeScrolls.append(
                    "depth=\(depth) editor=\(scroll === editor?.textView.enclosingScrollView) " +
                        "ownedWindow=\(scroll.window === mounted.window) " +
                        "clip=\(scroll.contentView.bounds) document=\(String(describing: scroll.documentView?.bounds))"
                )
            }
            view.subviews.forEach { describeScrolls($0, depth: depth + 1) }
        }
        describeScrolls(mounted.content, depth: 0)
        let active = PreviewPagingProbe.shared.activeBlockCount
        print("Large Preview timeout \(stage): parsed=\(parse?.document?.blocks.count ?? -1) " +
            "published=\(parse?.publishedText?.utf8.count ?? -1) active=\(active) " +
            "peak=\(PreviewPagingProbe.shared.peakActiveBlocks) scrolls=\(scrolls) labels=\(labels) " +
            "previewOffset=\(preview?.contentView.bounds.origin.y ?? -1) " +
            "previewNodes=\(previewNodes.count) previewLabels=\(previewLabels) nativeScrolls=\(nativeScrolls)")
        try #require(condition(), "No authored text was recognized in the rendered viewport by the deadline")
    }

    private static func previewScrollIfPresent(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem
    ) -> NSScrollView? {
        var result: [NSScrollView] = []
        func visit(_ view: NSView, depth: Int) {
            guard depth < 60 else { return }
            if let scroll = view as? NSScrollView,
               scroll !== editor.textView.enclosingScrollView,
               scroll.window === mounted.window,
               // The 1 MiB outline can itself overflow vertically. Preview
               // Only occupies the document pane, not the narrow sidebar.
               scroll.contentView.bounds.width > mounted.content.bounds.width / 2,
               let document = scroll.documentView,
               document.bounds.height > scroll.contentView.bounds.height + 50 {
                result.append(scroll)
            }
            for child in view.subviews {
                visit(child, depth: depth + 1)
            }
        }
        visit(mounted.content, depth: 0)
        return result.count == 1 ? result[0] : nil
    }

    private static func hasRenderedViewportText(_ text: String, in scroll: NSScrollView) -> Bool {
        HeadingNativeHarness.renderedViewportTextFrame(text, in: scroll) != nil
    }
}
