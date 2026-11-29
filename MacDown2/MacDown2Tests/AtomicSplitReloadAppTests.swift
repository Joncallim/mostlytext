import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import MarkdownEngine
import Testing
import Workspace

/// A file-backed replacement through the mounted production controller,
/// editor and Preview. The file monitor's event transport is held here; its
/// real atomic-replacement classification has separate filesystem coverage.
@MainActor
struct AtomicSplitReloadAppTests {
    @Test(.timeLimit(.minutes(2)))
    func cleanAtomicReplacementRetainsBothSplitViewReadingPositions() async throws {
        let directory = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("reading.md")
        let source = Self.source()
        try source.write(to: url, atomically: false, encoding: .utf8)
        let mounted = try await HeadingNativeHarness.mount(
            source: source, layout: .split(fraction: 0.5), fileURL: url
        )
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let controller = mounted.fixture.controller
        let identity = mounted.fixture.tabID.uuidString
        let system = try #require(controller.editorStore.existingSystem(for: identity))
        let parse = controller.parseStore.session(for: identity)
        try await HeadingNativeHarness.wait(in: mounted, stage: "file-backed split Preview") {
            parse.publishedText == source && !parse.isParsing
        }
        let preview = try HeadingNativeHarness.previewScroll(in: mounted, editor: system)
        let editorScroll = try #require(system.textView.enclosingScrollView)
        let target = (source as NSString).range(of: "ROW-150", options: .literal)
        try #require(target.location != NSNotFound)
        system.textView.setSelectedRange(NSRange(location: target.location, length: 0))
        system.textView.scrollRangeToVisible(target)
        let (editorBefore, previewBefore) = try await Self.stableSplitOffsets(
            in: mounted, editor: editorScroll, preview: preview, stage: "before replacement"
        )
        let sourceLineBefore = try #require(parse.document?.sourceMap)
            .line(atUTF16Offset: system.topVisibleUTF16Offset)

        // Keep the line-150 position and total geometry stable while changing
        // real disk bytes and the file object identity at the same URL.
        let replacementText = source.replacingOccurrences(of: "ordinary ROW-010", with: "modified ROW-010")
        try #require(replacementText != source && replacementText.utf16.count == source.utf16.count)
        await controller.externalFileController.monitor.cancel()
        let snapshot = try Self.atomicallyReplace(url, with: replacementText)
        controller.externalFileController.handle(.available(snapshot))
        try await Self.awaitSettledReload(
            in: mounted, controller: controller, system: system, parse: parse,
            expected: replacementText
        )
        let (editorAfter, previewAfter) = try await Self.stableSplitOffsets(
            in: mounted, editor: editorScroll, preview: preview, stage: "after replacement"
        )
        let sourceLineAfter = try #require(parse.document?.sourceMap)
            .line(atUTF16Offset: system.topVisibleUTF16Offset)
        #expect(system.selectedRange.location == target.location)
        #expect(abs(sourceLineAfter - sourceLineBefore) <= 2,
                "Editor visible source line shifted: \(sourceLineBefore) → \(sourceLineAfter)")
        print("atomic split source top lines: \(sourceLineBefore) → \(sourceLineAfter)")
        Self.expectPreservedOffsets(editor: (editorBefore, editorAfter), preview: (previewBefore, previewAfter))
        #expect(controller.model.activeDocument?.state == .clean)
    }

    private static func awaitSettledReload(
        in mounted: HeadingNativeHarness.Mounted, controller: WindowController,
        system: EditorTextSystem, parse: MarkdownParseSession, expected: String
    ) async throws {
        let reloadStart = ProcessInfo.processInfo.systemUptime
        var reportedFiveSecondState = false
        while ProcessInfo.processInfo.systemUptime - reloadStart < 15 {
            mounted.content.layoutSubtreeIfNeeded()
            mounted.window.displayIfNeeded()
            if controller.model.activeDocument?.text == expected,
               system.text == expected, parse.publishedText == expected, !parse.isParsing {
                break
            }
            if !reportedFiveSecondState, ProcessInfo.processInfo.systemUptime - reloadStart >= 5 {
                reportedFiveSecondState = true
                reportReloadState(controller: controller, system: system, parse: parse, expected: expected)
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        reportReloadState(controller: controller, system: system, parse: parse, expected: expected)
        print("atomic split reload settlement: \(ProcessInfo.processInfo.systemUptime - reloadStart)s")
        try #require(controller.model.activeDocument?.text == expected,
                     "The file-backed model must publish the replacement")
        try #require(system.text == expected, "The mounted editor must publish the replacement")
        try #require(parse.publishedText == expected, "Preview must publish the current replacement")
        try #require(!parse.isParsing, "All scheduled and superseded parse work must settle")
    }

    private static func source() -> String {
        (0 ..< 300).map { index in
            "ROW-\(String(format: "%03d", index)) Paragraph with ordinary ROW-" +
                "\(String(format: "%03d", index)) words and visible line content.\n"
        }.joined(separator: "\n")
    }

    private static func stableSplitOffsets(
        in mounted: HeadingNativeHarness.Mounted, editor: NSScrollView,
        preview: NSScrollView, stage: String
    ) async throws -> (CGFloat, CGFloat) {
        let start = ProcessInfo.processInfo.systemUptime
        var previous: (CGFloat, CGFloat)?
        var stableSamples = 0
        var offsets: (CGFloat, CGFloat) = (0, 0)
        while ProcessInfo.processInfo.systemUptime - start < 15 {
            mounted.content.layoutSubtreeIfNeeded()
            mounted.window.displayIfNeeded()
            offsets = (editor.contentView.bounds.origin.y, preview.contentView.bounds.origin.y)
            if let previous, offsets.0 > 100, offsets.1 > 100,
               abs(offsets.0 - previous.0) < 1, abs(offsets.1 - previous.1) < 1 {
                stableSamples += 1
            } else {
                stableSamples = 0
            }
            if stableSamples >= 10 {
                break
            }
            previous = offsets
            try await Task.sleep(for: .milliseconds(50))
        }
        print("atomic split \(stage) offsets: editor \(offsets.0); Preview \(offsets.1); " +
            "stable samples \(stableSamples)")
        try #require(stableSamples >= 10, "Both panes must settle away from the top \(stage)")
        return offsets
    }

    private static func atomicallyReplace(_ url: URL, with text: String) throws -> FileSnapshot {
        let temporary = url.deletingLastPathComponent().appendingPathComponent("replacement.md")
        try text.write(to: temporary, atomically: false, encoding: .utf8)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
        let disk = try FileDocument(fileURL: url).load()
        return try FileSnapshot(
            text: disk.text, encoding: disk.encoding.encoding, bom: disk.encoding.bom,
            revision: #require(disk.lastKnownRevision)
        )
    }

    private static func expectPreservedOffsets(editor: (CGFloat, CGFloat), preview: (CGFloat, CGFloat)) {
        #expect(abs(editor.1 - editor.0) <= max(100, editor.0 * 0.05),
                "Editor reading position shifted: \(editor.0) → \(editor.1)")
        #expect(abs(preview.1 - preview.0) <= max(100, preview.0 * 0.05),
                "Preview reading position shifted: \(preview.0) → \(preview.1)")
        print("atomic split reload offsets: editor \(editor.0) → \(editor.1); Preview \(preview.0) → \(preview.1)")
    }

    private static func reportReloadState(
        controller: WindowController, system: EditorTextSystem,
        parse: MarkdownParseSession, expected: String
    ) {
        print("atomic split reload state: model=\(controller.model.activeDocument?.text == expected) " +
            "editor=\(system.text == expected) parse=\(parse.publishedText == expected) " +
            "busy=\(parse.isParsing) revision=\(parse.document?.revision ?? -1) " +
            "completed=\(parse.completedParseCount)")
    }
}
