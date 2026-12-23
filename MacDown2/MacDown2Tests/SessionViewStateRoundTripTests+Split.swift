import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    enum Opening: CaseIterable, Sendable {
        case split, paged, editorOnly, previewOnly

        var layout: PreviewLayoutMode {
            switch self {
            case .split, .paged: .split(fraction: 0.5)
            case .editorOnly: .editorOnly
            case .previewOnly: .previewOnly
            }
        }
    }

    /// Restore through the same WindowCoordinator that consumes the saved
    /// tab. No wheel, explicit jump, or test callback starts synchronization.
    @Test(arguments: Opening.allCases)
    func splitPreviewRestoresTheEditorsVisibleSection(opening: Opening) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let paged = opening == .paged
        let headingCount = paged ? 640 : 120
        let source = (0 ..< headingCount).map { String(format: "## Section %04d\r\n\r\n", $0) }.joined()
        let url = directory.appendingPathComponent("sections.md")
        try Data(source.utf8).write(to: url)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let coordinator = makeCoordinator(sessions: MemorySessionStore(), recovery: recovery)
        let selection = (source as NSString).range(of: paged ? "Section 0160" : "Section 0040")
        let tab = try WorkspaceTab(
            document: FileDocument(fileURL: url, recoveryBuffer: recovery).load(),
            cursorPosition: selection.location, selectionLength: selection.length,
            scrollOffset: paged ? 6600 : 1500, previewLayout: opening.layout
        )
        let (restored, presented) = coordinator.restore(tabs: [tab])
        let controller = try #require(restored)
        let fixture = TextFilterCoordinatorTests.Fixture(
            coordinator: coordinator,
            controller: controller,
            tabID: tab.id
        )
        defer { MathPreviewLiveSourceTests.dispose(fixture) }
        let window = try #require(presented)
        let content = try #require(window.contentView)
        let mounted = HeadingNativeHarness.Mounted(fixture: fixture, window: window, content: content, source: source)
        let editor = try #require(controller.editorStore.existingSystem(for: tab.id.uuidString))
        if opening == .editorOnly || opening == .previewOnly {
            try await HeadingNativeHarness.wait(in: mounted, stage: "initial single pane") {
                let parsed = controller.parseStore.session(for: tab.id.uuidString).publishedText
                guard parsed?.utf8.elementsEqual(source.utf8) == true else { return false }
                if opening == .editorOnly {
                    return editor.scrollOffset > 0 && editor.topVisibleUTF16Offset > 0
                }
                return controller.markdownPreviewNavigation.mounted?.scroll.map.entries.isEmpty == false
            }
            controller.model.tabStore.setPreviewLayout(.split(fraction: 0.5), for: tab.id)
        }
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: paged ? 96 : 12)
        #expect(editor.selectedRange == selection)
        #expect(editor.textView.string.utf8.elementsEqual(source.utf8))
        #expect(try Data(contentsOf: url) == Data(source.utf8))
    }

    private func requireAlignedViewport(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, minimum: Int
    ) async throws {
        let window = mounted.window
        let rowLength = ("## Section 0000\r\n\r\n" as NSString).length
        var matchedSince: ContinuousClock.Instant?
        var matchedSection: Int?
        var lastPosition = "no rendered Preview"
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            mounted.content.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            if let preview = LargeMarkdownPreviewAppTests.previewScrollIfPresent(in: mounted, editor: editor) {
                let section = editor.topVisibleUTF16Offset / rowLength
                // The first heading can be clipped. Read the next one from
                // the rendered viewport, never the estimated height of remote pages.
                let marker = String(format: "Section %04d", section + 1)
                let clip = preview.contentView
                let frame = window.convertToScreen(clip.convert(clip.bounds, to: nil))
                let label = HeadingNativeHarness.renderedViewportTextFrame(
                    marker,
                    in: preview,
                    diagnostic: matchedSince == nil
                )
                let distance = frame.maxY - (label?.midY ?? -.infinity)
                lastPosition = "editor section \(section), \(marker) at \(distance), origin \(clip.bounds.minY)"
                if section > minimum, (0 ... 140).contains(distance) {
                    if matchedSection != section {
                        matchedSince = nil
                    }
                    matchedSection = section
                    let start = matchedSince ?? .now
                    matchedSince = start
                    if start.duration(to: .now) >= .milliseconds(350) {
                        print("Restored split Preview \(lastPosition)")
                        return
                    }
                } else {
                    matchedSince = nil
                }
            } else {
                matchedSince = nil
            }
            try await Task.sleep(for: .milliseconds(60))
        }
        Issue.record("Restored split never settled together. \(lastPosition)")
    }
}
