import AppKit
import FileCore
import Foundation
@testable import MacDown2
import MarkdownEngine
import Preview
import SwiftUI
import Testing
import Themes

@MainActor
@Suite("Secured Markdown stable viewport", .serialized)
struct SecuredMarkdownViewportTests {
    private let parserIdentity = UUID()

    @Test func resourceFrameReplacementKeepsTheNativeScrollContainerPositionAndFocus() async throws {
        let source = (0 ..< 29).map { "## ROW-\($0)-END\n\n" }.joined() + "## OLD-29-END\n"
        let newerSource = source.replacingOccurrences(of: "OLD-29-END", with: "NEW-29-END")
        let engine = ParseEngine()
        let firstParse = try await engine.parse(source, revision: 1)
        let secondParse = try await engine.parse(newerSource, revision: 2)
        let document = FileDocument(text: newerSource)
        let tabID = UUID()
        let owner = PreviewResourceWindowState()
        owner.setCurrentPreviewDocument { (tabID, document) }
        let recorder = ViewportResourceRecorder()
        let host = NSHostingView(rootView: view(document, (firstParse, source), tabID, owner, recorder))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        let application = NSApplication.shared
        if !NSRunningApplication.current.isFinishedLaunching {
            application.finishLaunching()
        }
        application.activate()
        window.makeKeyAndOrderFront(nil)
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        defer {
            owner.close()
            window.orderOut(nil)
            window.close()
        }
        let original = try await readyScroll(in: host, recorder: recorder, after: nil, lastMarker: "OLD-29-END")
        let firstID = try #require(recorder.loadID)
        original.contentView.scroll(to: NSPoint(x: 0, y: 400))
        original.reflectScrolledClipView(original.contentView)
        let offset = original.contentView.bounds.origin.y
        #expect(offset > 150, "The real Preview must be scrolled before replacement")
        let focus = try #require(window.firstResponder)
        host.rootView = view(document, (secondParse, newerSource), tabID, owner, recorder)
        let replacement = try await readyScroll(in: host, recorder: recorder, after: firstID, lastMarker: "NEW-29-END")
        #expect(replacement === original, "Resource replacement must retain the native scroll container")
        #expect(abs(replacement.contentView.bounds.origin.y - offset) < 1)
        #expect(window.firstResponder === focus)
    }

    @Test func replacingTheVisibleBlockKeepsThePreviewViewport() async throws {
        let source = (0 ..< 170).map { "## ROW-\($0)-END\n\n" }.joined()
        let newerSource = source.replacingOccurrences(of: "ROW-150-END", with: "ROW-150-NEW")
        let engine = ParseEngine()
        let firstParse = try await engine.parse(source, revision: 1)
        let secondParse = try await engine.parse(newerSource, revision: 2)
        let document = FileDocument(text: newerSource)
        let tabID = UUID()
        let owner = PreviewResourceWindowState()
        owner.setCurrentPreviewDocument { (tabID, document) }
        let recorder = ViewportResourceRecorder()
        let host = NSHostingView(rootView: view(document, (firstParse, source), tabID, owner, recorder))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        let application = NSApplication.shared
        if !NSRunningApplication.current.isFinishedLaunching {
            application.finishLaunching()
        }
        application.activate()
        window.makeKeyAndOrderFront(nil)
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        defer {
            owner.close()
            window.orderOut(nil)
            window.close()
        }

        let original = try await readyScroll(
            in: host, recorder: recorder, after: nil, lastMarker: "ROW-169-END", rowCount: 1
        )
        let priorOffset = try await anchorDeepInPreview(
            original, host: host, recorder: recorder, source: source, parsed: firstParse
        )
        let firstID = try #require(recorder.loadID)

        host.rootView = view(document, (secondParse, newerSource), tabID, owner, recorder)
        let replacement = try await readyScroll(
            in: host, recorder: recorder, after: firstID, lastMarker: "ROW-150-NEW", rowCount: 1
        )
        let settledOffset = try await settledViewportOffset(replacement, host: host, near: priorOffset)
        #expect(replacement === original)
        let afterOffset = settledOffset
        #expect(abs(afterOffset - priorOffset) < 100,
                "prior=\(priorOffset) after=\(afterOffset) measured=\(recorder.controller.blockHeights.count)")
        #expect(recorder.controller.targetSourceLine != 1,
                "Preview layout must not ask the editor to scroll to the first source line")
    }

    private func settledViewportOffset(_ scroll: NSScrollView, host: NSView, near expected: CGFloat) async throws
        -> CGFloat {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        var consecutiveMatches = 0
        while ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            let offset = scroll.contentView.bounds.origin.y
            consecutiveMatches = abs(offset - expected) < 100 ? consecutiveMatches + 1 : 0
            if consecutiveMatches >= 12 {
                return offset
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        return scroll.contentView.bounds.origin.y
    }

    private func anchorDeepInPreview(
        _ scroll: NSScrollView, host: NSView, recorder: ViewportResourceRecorder,
        source: String, parsed: MarkdownDocument
    ) async throws -> CGFloat {
        recorder.controller.update(map: ScrollSyncMap(blocks: PreviewBlock.blocks(from: parsed, text: source)))
        let measurementDeadline = ContinuousClock.now.advanced(by: .seconds(5))
        while recorder.controller.blockHeights.count < 170, ContinuousClock.now < measurementDeadline {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(recorder.controller.blockHeights.count == 170, "Anchor against measured Preview blocks")
        let changedBlockStart = (0 ..< 150).reduce(0.0) { $0 + recorder.controller.blockHeights[$1, default: 0] }
        let changedBlockHeight = recorder.controller.blockHeights[150, default: 0]
        let viewportHeight = Double(scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(changedBlockStart - viewportHeight / 2)))
        scroll.reflectScrolledClipView(scroll.contentView)
        let priorOffset = scroll.contentView.bounds.origin.y
        #expect(priorOffset > 1000, "The visible replacement must begin below the top of Preview")
        #expect(changedBlockStart < Double(priorOffset) + viewportHeight &&
            changedBlockStart + changedBlockHeight > Double(priorOffset),
            "The changed row must intersect the actual native viewport")
        recorder.controller.previewContentOffsetDidChange(Double(priorOffset))
        let topLine = try #require(recorder.controller.targetSourceLine)
        #expect(topLine > 200, "The mounted scroll offset must resolve near the changed block")
        recorder.controller.targetSourceLine = nil
        recorder.controller.editorDidScroll(toLine: topLine)
        recorder.controller.targetPreviewFraction = nil
        return priorOffset
    }

    @ViewBuilder
    private func view(
        _ document: FileCore.FileDocument,
        _ published: (document: MarkdownDocument, text: String),
        _ tabID: UUID,
        _ owner: PreviewResourceWindowState,
        _ recorder: ViewportResourceRecorder
    ) -> some View {
        if let frame = PreviewResourceParsedFrame(parserIdentity: parserIdentity, document: published.document) {
            SecuredMarkdownResourceHost(tabID: tabID, document: document,
                                        sourceGeneration: document.mutationGeneration,
                                        parsedFrame: frame, publishedText: published.text) { loader, id in
                TextualMarkdownPreview(document: published.document, text: published.text,
                                       theme: PreviewTheme(theme: BundledThemes.light), controller: recorder.controller,
                                       resourceImageLoader: loader, resourceLoadID: id)
                    .onChange(of: id, initial: true) { _, value in recorder.loadID = value }
            }
            .environment(\.previewResourceWindowState, owner)
        }
    }

    private func readyScroll(in host: NSView, recorder: ViewportResourceRecorder,
                             after prior: UUID?, lastMarker: String, rowCount: Int = 29) async throws -> NSScrollView {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            host.window?.displayIfNeeded()
            if let id = recorder.loadID, id != prior, let scroll = overflowingScroll(in: host),
               containsAllRows(in: host, lastMarker: lastMarker, rowCount: rowCount) {
                return scroll
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let values = accessibleValues(in: host)
        var containers: [String] = []
        func describe(_ view: NSView, depth: Int) {
            guard depth < 30 else { return }
            if let scroll = view as? NSScrollView {
                containers
                    .append(
                        "clip=\(scroll.contentView.bounds) document=\(String(describing: scroll.documentView?.bounds))"
                    )
            }
            view.subviews.forEach { describe($0, depth: depth + 1) }
        }
        describe(host, depth: 0)
        Issue.record("""
        The actual overflowing Preview did not publish its new resource frame and final row.
        prior=\(String(describing: prior)) current=\(String(describing: recorder.loadID)); marker=\(lastMarker)
        Scroll containers: \(containers.joined(separator: "; "))
        Native text: \(values.prefix(80).joined(separator: " | "))
        """)
        throw CocoaError(.coderInvalidValue)
    }

    private func overflowingScroll(in view: NSView) -> NSScrollView? {
        var candidates: [NSScrollView] = []
        func visit(_ view: NSView) {
            if let scroll = view as? NSScrollView, let content = scroll.documentView,
               content.bounds.height > scroll.contentView.bounds.height + 200 {
                candidates.append(scroll)
            }
            view.subviews.forEach(visit)
        }
        visit(view)
        return candidates.count == 1 ? candidates[0] : nil
    }

    private func containsAllRows(in host: NSView, lastMarker: String, rowCount: Int) -> Bool {
        let values = accessibleValues(in: host)
        let markers = (0 ..< rowCount - 1).map { "ROW-\($0)-END" } + [lastMarker]
        return markers.allSatisfy { marker in values.contains { $0.contains(marker) } }
    }

    private func accessibleValues(in host: NSView) -> [String] {
        var values: [String] = []
        for node in HeadingNativeHarness.nodes(in: host) {
            for name in ["accessibilityLabel", "accessibilityValue"] {
                let selector = NSSelectorFromString(name)
                guard node.responds(to: selector), let value = node.perform(selector)?.takeUnretainedValue() else {
                    continue
                }
                if let value = value as? String {
                    values.append(value)
                }
                if let value = value as? NSAttributedString {
                    values.append(value.string)
                }
            }
        }
        return values
    }
}

extension SecuredMarkdownViewportTests {
    @Test func replacingTallVisibleBlockKeepsItsWithinBlockPositionAfterEditorEcho() async throws {
        // A fenced code block has its own compact Textual viewport on this
        // host, so it does not exercise an overflowing Preview block. Soft
        // lines in one paragraph make the measured block itself tall.
        let lines = (0 ..< 80).map {
            "paragraph line-\(String(format: "%03d", $0)) has enough ordinary words to wrap in Preview\n"
        }.joined()
        let source = "# TOP\n\n" + lines + "\n# TAIL-END\n"
        let newerSource = source.replacingOccurrences(of: "line-040", with: "line-NEW")
        let engine = ParseEngine()
        let firstParse = try await engine.parse(source, revision: 1)
        let secondParse = try await engine.parse(newerSource, revision: 2)
        let document = FileDocument(text: newerSource)
        let tabID = UUID()
        let owner = PreviewResourceWindowState()
        owner.setCurrentPreviewDocument { (tabID, document) }
        let recorder = ViewportResourceRecorder()
        let host = NSHostingView(rootView: view(document, (firstParse, source), tabID, owner, recorder))
        let window = makeTallBlockWindow(host: host)
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        defer {
            owner.close()
            window.orderOut(nil)
            window.close()
        }

        let original = try await readyScroll(
            in: host, recorder: recorder, after: nil, lastMarker: "TAIL-END", rowCount: 1
        )
        let tallHeight = try await measuredHeight(at: 1, recorder: recorder, host: host)
        let viewportHeight = Double(original.contentView.bounds.height)
        #expect(tallHeight > viewportHeight)
        let withinBlockOffset = (tallHeight - viewportHeight) / 2
        let desiredOffset = recorder.controller.blockHeights[0, default: 0] + withinBlockOffset
        original.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(desiredOffset)))
        original.reflectScrolledClipView(original.contentView)
        let priorOffset = original.contentView.bounds.origin.y
        #expect(abs(Double(priorOffset) - desiredOffset) < 20)
        recorder.controller.previewContentOffsetDidChange(Double(priorOffset))
        let echoLine = try #require(recorder.controller.targetSourceLine)
        recorder.controller.targetSourceLine = nil
        recorder.controller.editorDidScroll(toLine: echoLine)
        recorder.controller.targetPreviewFraction = nil
        let firstID = try #require(recorder.loadID)

        host.rootView = view(document, (secondParse, newerSource), tabID, owner, recorder)
        let replacement = try await readyScroll(
            in: host, recorder: recorder, after: firstID, lastMarker: "line-NEW", rowCount: 1
        )
        _ = try await measuredHeight(at: 1, recorder: recorder, host: host)
        let settledOffset = try await settledViewportOffset(replacement, host: host, near: priorOffset)
        #expect(replacement === original)
        #expect(abs(settledOffset - priorOffset) < 100,
                "tall block prior=\(priorOffset) after=\(settledOffset)")
    }

    private func makeTallBlockWindow(host: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        let application = NSApplication.shared
        if !NSRunningApplication.current.isFinishedLaunching {
            application.finishLaunching()
        }
        application.activate()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private func measuredHeight(at index: Int, recorder: ViewportResourceRecorder, host: NSView) async throws
        -> Double {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while recorder.controller.blockHeights[index, default: 0] <= 0,
              ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        return try #require(recorder.controller.blockHeights[index])
    }
}

@MainActor
private final class ViewportResourceRecorder {
    let controller = ScrollSyncController()
    var loadID: UUID?
}
