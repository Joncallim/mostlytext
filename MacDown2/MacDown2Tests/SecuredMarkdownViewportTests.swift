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

    @Test func renderedMarkerNeedsTheExactEditedRowAndItsNeighbour() {
        let old = "ROW-150-END"
        let new = "ROW-150-NEW"
        let next = "ROW-151-END"
        func index(_ labels: [String]) -> Int? {
            HeadingNativeHarness.markerIndex(new, followedBy: next, in: labels)
        }
        #expect(index(["ROW-149-END", new, next]) == 1)
        #expect(index([old, next]) == nil)
        #expect(index(["ROW-78-END", "ROW-79-END"]) == nil)
        #expect(index(["X" + new, next]) == nil)
        #expect(index([new]) == nil)
        #expect(index([new, old, next]) == nil)
        #expect(index([next, new]) == nil)
        #expect(index([new, next, new]) == nil)
        #expect(index([old, new, next]) == nil)
        #expect(index([new, next, old]) == nil)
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
        let priorFrame = try await anchorDeepInPreview(original, host: host, recorder: recorder)
        let priorOffset = original.contentView.bounds.origin.y
        let firstID = try #require(recorder.loadID)

        host.rootView = view(document, (secondParse, newerSource), tabID, owner, recorder)
        let replacement = try await readyScroll(
            in: host, recorder: recorder, after: firstID, lastMarker: "ROW-150-NEW", rowCount: 1
        )
        let afterFrame = try await visibleMarkerFrame("ROW-150-NEW", in: replacement, host: host)
        #expect(replacement === original)
        let afterOffset = replacement.contentView.bounds.origin.y
        #expect(abs(afterFrame.midY - priorFrame.midY) < 100,
                "row moved: y \(priorFrame.midY) -> \(afterFrame.midY); offset \(priorOffset) -> \(afterOffset)")
        #expect(recorder.controller.targetSourceLine != 1,
                "Preview layout must not ask the editor to scroll to the first source line")
    }

    func settledViewportOffset(_ scroll: NSScrollView, host: NSView, near expected: CGFloat) async throws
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
        _ scroll: NSScrollView, host: NSView, recorder: ViewportResourceRecorder
    ) async throws -> CGRect {
        let measurementDeadline = ContinuousClock.now.advanced(by: .seconds(5))
        while recorder.controller.blockHeights.count < 170, ContinuousClock.now < measurementDeadline {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(recorder.controller.blockHeights.count == 170, "Anchor against measured Preview blocks")
        // Scroll through the production controller, then require the actual
        // changed row's AX frame to intersect the native viewport. A pixel
        // offset computed from first-positive Textual heights is not proof
        // that row 150 is visible: later Textual layout can change all rows.
        recorder.controller.jump(toLine: 301)
        let frame = try await visibleMarkerFrame("ROW-150-END", in: scroll, host: host)
        #expect(scroll.contentView.bounds.origin.y > 1000)
        return frame
    }

    private func visibleMarkerFrame(_ marker: String, in scroll: NSScrollView, host: NSView) async throws -> CGRect {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        var readings = HeadingNativeHarness.MarkerReadings(marker, followedBy: "ROW-151-END")
        while ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            host.window?.displayIfNeeded()
            if let frame = readings.sample(scroll, native: {
                nativeMarkerFrame(marker, in: scroll, host: host)
            }, until: deadline), ContinuousClock.now < deadline {
                print("Preview rendered marker \(marker) at \(frame) with \(readings.streak) observations")
                return frame
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        reportMissingMarker(marker, scroll: scroll, host: host)
        throw CocoaError(.coderInvalidValue)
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
    private func nativeMarkerFrame(_ marker: String, in scroll: NSScrollView, host: NSView) -> CGRect? {
        guard let window = scroll.window else { return nil }
        let clipInWindow = scroll.contentView.convert(scroll.contentView.bounds, to: nil)
        let clipOnScreen = window.convertToScreen(clipInWindow)
        for node in HeadingNativeHarness.nodes(in: host) {
            guard let accessible = node as? any NSAccessibilityProtocol,
                  accessible.accessibilityLabel()?.contains(marker) == true ||
                  (accessible.accessibilityValue() as? String)?.contains(marker) == true
            else { continue }
            let frame = accessible.accessibilityFrame()
            let role = accessible.accessibilityRole()?.rawValue
            // The document's aggregate AX node can contain every row while
            // intersecting the clip. Require the small rendered heading node.
            if role == "AXStaticText" || role == "AXHeading",
               frame.height > 0, frame.height < min(100, clipOnScreen.height / 2),
               frame.intersects(clipOnScreen) {
                return frame
            }
        }
        return nil
    }

    private func reportMissingMarker(_ marker: String, scroll: NSScrollView, host: NSView) {
        let candidates = markerCandidates(marker, in: host)
        print("Insufficient stable observations for \(marker): \(candidates); " +
            "offset=\(scroll.contentView.bounds.origin.y)")
        HeadingNativeHarness.captureVisiblePreview(scroll, name: "missing-\(marker)")
        _ = HeadingNativeHarness.renderedViewportTextFrame(marker, in: scroll, diagnostic: true)
    }

    private func markerCandidates(_ marker: String, in view: NSView) -> [String] {
        let nodes = HeadingNativeHarness.nodes(in: view)
        let matches = nodes.compactMap { node -> String? in
            guard let accessible = node as? any NSAccessibilityProtocol,
                  accessible.accessibilityLabel()?.contains(marker) == true ||
                  (accessible.accessibilityValue() as? String)?.contains(marker) == true
            else { return nil }
            return "\(accessible.accessibilityRole()?.rawValue ?? "nil") \(accessible.accessibilityFrame())"
        }
        return matches.isEmpty ? ["scanned=\(nodes.count)"] : matches
    }

    @Test func replacingTallVisibleBlockKeepsItsWithinBlockPositionAfterEditorEcho() async throws {
        // A fenced code block has its own compact Textual viewport on this
        // host, and a soft-line paragraph initially measures as one line.
        // One block quote with many child paragraphs must make the outer
        // Preview block itself taller than the native viewport.
        let lines = (0 ..< 80).map {
            "> paragraph line-\(String(format: "%03d", $0)) has ordinary words to render\n>\n"
        }.joined()
        let source = "# TOP\n\n" + lines + "\n# TAIL-END\n"
        let newerSource = source.replacingOccurrences(of: "line-040", with: "line-NEW")
        let engine = ParseEngine()
        let firstParse = try await engine.parse(source, revision: 1)
        let secondParse = try await engine.parse(newerSource, revision: 2)
        #expect(firstParse.blocks.count == 3)
        #expect(secondParse.blocks.count == 3)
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
        let viewportHeight = Double(original.contentView.bounds.height)
        let (tallHeight, priorOffset) = try await primeTallPosition(
            original, viewportHeight: viewportHeight, recorder: recorder, host: host
        )
        let firstID = try #require(recorder.loadID)

        host.rootView = view(document, (secondParse, newerSource), tabID, owner, recorder)
        let replacement = try await readyScroll(
            in: host, recorder: recorder, after: firstID, lastMarker: "line-NEW", rowCount: 1
        )
        let replacementHeight = try await measuredHeight(
            at: 1, above: viewportHeight, recorder: recorder, host: host, scroll: replacement
        )
        let settledOffset = try await settledViewportOffset(replacement, host: host, near: priorOffset)
        print("Tall replacement geometry: prior=\(priorOffset) after=\(settledOffset) " +
            "first=\(recorder.controller.blockHeights[0, default: 0]) " +
            "block=\(recorder.controller.blockHeights[1, default: 0]) " +
            "clip=\(replacement.contentView.bounds.height) document=\(replacement.documentView?.bounds.height ?? -1) " +
            "target=\(String(describing: recorder.controller.targetPreviewBlock))")
        #expect(replacement === original)
        #expect(abs(settledOffset - priorOffset) < 100,
                "prior=\(priorOffset) after=\(settledOffset) heights=\(tallHeight),\(replacementHeight)")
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
}

@MainActor
final class ViewportResourceRecorder {
    let controller = ScrollSyncController()
    var loadID: UUID?
}
