import AppKit
@testable import EditorCore
@testable import Highlighting
import Testing
import Themes

extension ViewportHighlighterIntegrationTests {
    @Test(.timeLimit(.minutes(2)))
    func settledJumpRepaintsWithoutALastBoundsNotification() async throws {
        let prefix = "## Origin\n\n" + String(repeating: "plain words\n\n", count: 120)
        let padding = String(repeating: "0123456789", count: 10) + "\n"
        let source = prefix + "## Destination\n\n```\n" + String(repeating: padding, count: 10000) + "```\n"
        let identity = UUID().uuidString
        var configuration = EditorConfiguration.default
        configuration.scrollsPastEnd = false
        let system = EditorTextSystem(identity: identity, initialText: source, configuration: configuration)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 750, height: 450))
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = scroll
        scroll.documentView = system.textView
        system.scrollView = scroll
        system.textView.frame.size.width = scroll.bounds.width
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        let syntaxStore = SyntaxHighlightStore()
        defer { syntaxStore.evictAll(); window.close() }
        let highlighter = try #require(syntaxStore.highlighter(
            for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
        ) as? NeonSyntaxHighlighter)
        let session = try #require(highlighter.viewportSession)
        await session.waitForPendingParse()
        let originColour = try await waitForForeground(in: system, at: 3)
        let headingColour = try #require(originColour)
        // The initial heading can have colour before the publication's
        // deferred coverage check runs. With Reduce Motion that check can
        // see the first jump immediately. Isolate the two settled redraws.
        let painter = try #require(highlighter.viewportPainter)
        let deadline = ContinuousClock.now + .seconds(1)
        while painter.hasPendingCoverageCheck || painter.refreshScheduled {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(1))
        }
        let storage = try #require(system.textView.textStorage)
        let readback = PresentationNotificationReadback()
        let observer = readback.observe(storage)
        defer { NotificationCenter.default.removeObserver(observer) }
        let target = prefix.utf16.count + 3
        try #require(foreground(in: system, at: target) == nil)
        let caret = NSRange(location: prefix.utf16.count - 1, length: 0)
        // Model the last reflow finishing without another clip bounds change.
        // No edit, manual paint or user scroll may be needed for the heading.
        scroll.contentView.postsBoundsChangedNotifications = false
        let visible = try await checkJump(in: system, to: caret, headingAt: target, colour: headingColour)
        let top = NSRange(location: 0, length: 0)
        let returned = try await checkJump(in: system, to: top, headingAt: 3, colour: headingColour)
        // Correct attributes alone can leave TextKit drawing cached plain glyphs.
        #expect(readback.ranges == [visible, returned])
        #expect(system.textView.string == source)
        #expect(session.fullParseCount == 1)
    }

    private func checkJump(in system: EditorTextSystem, to caret: NSRange,
                           headingAt offset: Int, colour: NSColor) async throws -> NSRange {
        await withCheckedContinuation { continuation in
            system.revealSelection(utf16Range: caret, flash: false, animated: true) { continuation.resume() }
        }
        let visible = try #require(system.visibleUTF16Range)
        try #require(NSLocationInRange(offset, visible))
        let destinationColour = try await waitForForeground(in: system, at: offset)
        #expect(destinationColour == colour)
        #expect(system.selectedRange == caret)
        return visible
    }

    private func waitForForeground(in system: EditorTextSystem, at offset: Int) async throws -> NSColor? {
        let deadline = ContinuousClock.now + .seconds(1)
        while ContinuousClock.now < deadline {
            if let colour = foreground(in: system, at: offset) {
                return colour
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        return foreground(in: system, at: offset)
    }

    private func foreground(in system: EditorTextSystem, at offset: Int) -> NSColor? {
        let content = system.contentStorage
        let origin = content.documentRange.location
        guard let start = content.location(origin, offsetBy: offset) else { return nil }
        var result: NSColor?
        system.layoutManager.enumerateRenderingAttributes(from: start, reverse: false) { _, attributes, range in
            if content.offset(from: origin, to: range.location) <= offset,
               offset < content.offset(from: origin, to: range.endLocation) {
                result = attributes[.foregroundColor] as? NSColor
            }
            return false
        }
        return result
    }
}
