import AppKit
import CryptoKit
import EditorCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

/// Source-equivalent to the private 1 MiB acceptance case in size and block
/// shape. The generated corpus is public and has its own recorded digest.
@MainActor
struct LargeMarkdownPreviewAppTests {
    @Test(.timeLimit(.minutes(1)))
    func fullSizeEditorOnlyDocumentActivatesActualPreviewContent() async throws {
        let source = Self.source()
        let utf8Bytes = source.utf8.count
        let utf16Units = (source as NSString).length
        let sha256 = SHA256.hash(data: Data(source.utf8))
            .map { String(format: "%02x", $0) }.joined()
        #expect(utf8Bytes == 1_048_576)
        #expect(utf16Units == 1_048_576)
        #expect(sha256 == "ab324bbbd9e042518abac16949cd8258ef3b6ca3b33c1fc2aeea057935216173")

        let mounted = try await HeadingNativeHarness.mount(source: source, layout: .editorOnly)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let identity = mounted.fixture.tabID.uuidString
        let parse = mounted.fixture.controller.parseStore.session(for: identity)
        try await wait(upTo: 15, in: mounted) {
            parse.document != nil && parse.publishedText == source && !parse.isParsing
        }
        let parsedBlocks = try #require(parse.document?.blocks.count)
        #expect(parsedBlocks == 24962)

        let start = ProcessInfo.processInfo.systemUptime
        mounted.fixture.controller.model.tabStore.setPreviewLayout(.previewOnly, for: mounted.fixture.tabID)
        try await wait(upTo: 10, in: mounted) {
            Self.hasAuthoredText("Section 00000", in: mounted.content)
        }
        let firstAccessibleText = ProcessInfo.processInfo.systemUptime - start
        let system = try #require(mounted.fixture.controller.editorStore.existingSystem(for: identity))
        let preview = try HeadingNativeHarness.previewScroll(in: mounted, editor: system)
        #expect(preview.documentView?.bounds.height ?? 0 > preview.contentView.bounds.height)
        #expect(mounted.fixture.controller.model.activeDocument?.text == source)
        print("large Preview source: \(utf8Bytes) UTF-8 bytes, \(utf16Units) UTF-16 units, " +
            "\(parsedBlocks) parsed blocks, sha256 \(sha256); first mounted authored text " +
            "and overflowing Preview after \(firstAccessibleText)s (accessibility, not pixel paint)")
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

    private func wait(
        upTo seconds: TimeInterval,
        in mounted: HeadingNativeHarness.Mounted,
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
        try #require(condition(), "No authored Preview content was painted by the bounded deadline")
    }

    private static func hasAuthoredText(_ text: String, in content: NSView) -> Bool {
        HeadingNativeHarness.nodes(in: content).contains { node in
            guard let accessible = node as? any NSAccessibilityProtocol else { return false }
            return accessible.accessibilityLabel()?.contains(text) == true ||
                (accessible.accessibilityValue() as? String)?.contains(text) == true
        }
    }
}
