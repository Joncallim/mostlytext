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

        let mounted = try await HeadingNativeHarness.mount(source: source, layout: .editorOnly)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let identity = mounted.fixture.tabID.uuidString
        let parse = mounted.fixture.controller.parseStore.session(for: identity)
        try await wait(upTo: 15, in: mounted) {
            parse.document != nil && parse.publishedText == source && !parse.isParsing
        }
        let parsedBlocks = try #require(parse.document?.blocks.count)
        #expect(parsedBlocks == 24_962)
        let parsed = try #require(parse.document)
        let sourceIdentity = "\(parsed.revision):\(parsed.sourceSHA256 ?? "unbound")"
        PreviewPagingProbe.shared.begin(sourceIdentity: sourceIdentity)
        defer { PreviewPagingProbe.shared.stop() }

        let start = ProcessInfo.processInfo.systemUptime
        mounted.fixture.controller.model.tabStore.setPreviewLayout(.previewOnly, for: mounted.fixture.tabID)
        try await wait(upTo: 10, in: mounted) {
            Self.hasAuthoredText("Section 00000", in: mounted.content)
        }
        let firstAccessibleTextSeconds = ProcessInfo.processInfo.systemUptime - start
        let system = try #require(mounted.fixture.controller.editorStore.existingSystem(for: identity))
        let preview = try HeadingNativeHarness.previewScroll(in: mounted, editor: system)
        #expect(preview.documentView?.bounds.height ?? 0 > preview.contentView.bounds.height)
        #expect(PreviewPagingProbe.shared.activeBlockCount > 0)
        #expect(PreviewPagingProbe.shared.peakActiveBlocks <= 512)
        let farOffset = try await navigateFarAndReturn(in: mounted, source: source, system: system, preview: preview)
        #expect(PreviewPagingProbe.shared.peakActiveBlocks <= 512)
        var edited = source
        let firstWord = try #require(edited.range(of: "ordinary"))
        edited.replaceSubrange(firstWord, with: "verified")
        let editedSource = edited
        let editStart = ProcessInfo.processInfo.systemUptime
        mounted.fixture.controller.model.tabStore.updateActiveDocument { $0.updatingText(editedSource) }
        try await wait(upTo: 10, in: mounted) {
            parse.publishedText == editedSource &&
                Self.hasAuthoredText("verified words to render", in: mounted.content)
        }
        let replacementAccessibleTextSeconds = ProcessInfo.processInfo.systemUptime - editStart
        #expect(mounted.fixture.controller.model.activeDocument?.text == editedSource)
        #expect(PreviewPagingProbe.shared.peakActiveBlocks <= 512)
        print("large Preview source: \(source.utf8.count) UTF-8 bytes, \((source as NSString).length) UTF-16 units, " +
              "\(parsedBlocks) parsed blocks, sha256 \(sha256); firstAccessibleText " +
              "and overflowing Preview after \(firstAccessibleTextSeconds)s; far and return offsets " +
              "\(farOffset), \(preview.contentView.bounds.origin.y); " +
              "replacementAccessibleText \(replacementAccessibleTextSeconds)s; mounted blocks peak " +
              "\(PreviewPagingProbe.shared.peakActiveBlocks), distinct " +
              "\(PreviewPagingProbe.shared.realizedBlockCount)")
    }

    nonisolated static func source() -> String {
        var result = String()
        result.reserveCapacity(1_048_576)
        for index in 0 ..< 12_480 {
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
        mounted.fixture.controller.outlineController.pendingJumpLineRange = 49_917 ... 49_917
        let farSelection = (source as NSString).range(of: "## Section 12479", options: .literal)
        try #require(farSelection.location != NSNotFound)
        try await wait(upTo: 10, in: mounted) {
            preview.contentView.bounds.origin.y > firstOffset + 10_000 &&
                Self.hasAuthoredText("Section 12479", in: mounted.content) &&
                system.selectedRange.location == farSelection.location
        }
        let farOffset = preview.contentView.bounds.origin.y
        mounted.fixture.controller.outlineController.pendingJumpLineRange = 1 ... 1
        try await wait(upTo: 10, in: mounted) {
            preview.contentView.bounds.origin.y < farOffset - 10_000 &&
                Self.hasAuthoredText("Section 00000", in: mounted.content)
        }
        return farOffset
    }

    private func wait(
        upTo seconds: TimeInterval,
        in mounted: HeadingNativeHarness.Mounted,
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while ProcessInfo.processInfo.systemUptime < deadline {
            mounted.content.layoutSubtreeIfNeeded()
            mounted.window.displayIfNeeded()
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition(), "No authored Preview accessibility text appeared by the bounded deadline")
    }

    private static func hasAuthoredText(_ text: String, in content: NSView) -> Bool {
        HeadingNativeHarness.nodes(in: content).contains { node in
            guard let accessible = node as? any NSAccessibilityProtocol else { return false }
            return accessible.accessibilityLabel()?.contains(text) == true ||
                (accessible.accessibilityValue() as? String)?.contains(text) == true
        }
    }
}
