import AppKit
@testable import EditorCore
@testable import Highlighting
import Testing

extension MarkdownViewportSessionTests {
    @Test func synchronousPaintReadsTheVisibleParagraphsOnce() async throws {
        let fixture = makePaintFixture()
        let system = fixture.system
        let session = fixture.session
        let scroll = fixture.scroll
        defer { fixture.window.close() }
        let source = system.textView.string
        var styled = 0
        let painter = MarkdownViewportPainter(textSystem: system, session: session) { _ in
            styled += 1
            return [.foregroundColor: NSColor.systemRed]
        }
        defer { painter.tearDown(); session.tearDown() }
        session.begin()
        await session.waitForPendingParse()
        try #require(!session.visibleTokens().isEmpty)
        painter.paintVisible()
        let before = scroll.reads
        _ = try #require(system.visibleUTF16Range)
        let oneLookup = scroll.reads - before
        try #require(oneLookup > 0)
        let baseline = scroll.reads
        let previous = styled
        painter.paintVisible()
        let work = scroll.reads - baseline
        #expect(styled > previous)
        #expect(work == oneLookup)
        #expect(system.textView.string == source)
    }

    @Test func supersededPaintCannotFinishValidationOrRequestAnOldRedraw() async throws {
        let fixture = makePaintFixture()
        let editor = fixture.system
        let session = fixture.session
        defer { fixture.window.close() }
        var hasInvalidated = false
        let painter = MarkdownViewportPainter(textSystem: editor, session: session) { _ in
            if !hasInvalidated {
                hasInvalidated = true
                session.invalidatePresentation()
            }
            return [.foregroundColor: NSColor.systemRed]
        }
        defer { painter.tearDown(); session.tearDown() }
        session.begin()
        await session.waitForPendingParse()
        let readback = PresentationNotificationReadback()
        let observer = try readback.observe(#require(editor.textView.textStorage))
        defer { NotificationCenter.default.removeObserver(observer) }
        painter.refreshAfterPublication(.parsed)
        #expect(hasInvalidated)
        #expect(readback.ranges.isEmpty)
        #expect(painter.validationPassCount == 0)
        painter.paintVisible()
        #expect(painter.validationPassCount == 1)
        #expect(readback.ranges.count == 1)
    }

    @Test func currentClipClearsMissingTokensButAChangedLifetimeCannotRepaint() async throws {
        let fixture = makePaintFixture()
        let system = fixture.system
        let session = fixture.session
        let scroll = fixture.scroll
        defer { fixture.window.close(); session.tearDown() }
        let range = try #require(system.visibleUTF16Range)
        let pending = session.application(for: range)
        #expect(pending.tokens.isEmpty)
        #expect(pending.range == range)
        #expect(pending.action == .replace)
        session.begin()
        await session.waitForPendingParse()
        let before = try #require(session.paintViewport())
        #expect(!session.application(for: range).tokens.isEmpty)
        scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: 550))
        let moved = try #require(system.visibleUTF16Range)
        try #require(NSIntersectionRange(range, moved).length == 0)
        #expect(session.application(for: range) == .noChange)
        #expect(session.application(for: range, measured: before) == .noChange)
        #expect(session.application(for: moved).range == moved)
        let current = try #require(session.paintViewport())
        #expect(session.application(for: moved, measured: current).range == moved)
        session.invalidatePresentation()
        #expect(session.application(for: moved, measured: current) == .noChange)
        session.tearDown()
        #expect(session.application(for: moved) == .noChange)
    }

    @Test func deferredCoverageCannotRepaintAfterPresentationChangeOrTeardown() async throws {
        let fixture = makePaintFixture()
        let session = fixture.session
        let scroll = fixture.scroll
        let system = fixture.system
        let painter = MarkdownViewportPainter(textSystem: system, session: session) { _ in
            [.foregroundColor: NSColor.systemRed]
        }
        defer { painter.tearDown(); session.tearDown(); fixture.window.close() }
        session.begin()
        await session.waitForPendingParse()
        let first = try #require(system.visibleUTF16Range)
        let readback = PresentationNotificationReadback()
        let observer = try readback.observe(#require(system.textView.textStorage))
        defer { NotificationCenter.default.removeObserver(observer) }
        painter.refreshAfterPublication(.parsed)
        try #require(painter.hasPendingCoverageCheck)
        scroll.contentView.postsBoundsChangedNotifications = false
        scroll.contentView.setBoundsOrigin(NSPoint(x: 0, y: 550))
        let second = try #require(system.visibleUTF16Range)
        try #require(NSIntersectionRange(first, second).length == 0)
        session.invalidatePresentation()
        for _ in 0 ..< 100 where painter.hasPendingCoverageCheck {
            await Task.yield()
        }
        #expect(!painter.hasPendingCoverageCheck)
        #expect(painter.validationPassCount == 1)
        #expect(readback.ranges == [first])

        painter.refreshAfterPublication(.parsed)
        try #require(painter.hasPendingCoverageCheck)
        painter.tearDown()
        #expect(!painter.hasPendingCoverageCheck)
        #expect(painter.validationPassCount == 2)
        #expect(readback.ranges == [first, second])
    }

    private struct PaintFixture {
        let system: EditorTextSystem
        let scroll: ViewportReadCounter
        let window: NSWindow
        let session: MarkdownViewportSession
    }

    private func makePaintFixture() -> PaintFixture {
        let source = "# Heading\n\n**bold** text\n" + String(repeating: "paragraph\n", count: 48)
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: source, configuration: .default)
        let frame = NSRect(x: 0, y: 0, width: 500, height: 240)
        let scroll = ViewportReadCounter(frame: frame)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scroll.documentView = system.textView
        system.scrollView = scroll
        window.contentView = scroll
        system.textView.frame = NSRect(x: 0, y: 0, width: 500, height: 2000)
        scroll.layoutSubtreeIfNeeded()

        let session = MarkdownViewportSession(textSystem: system, registry: GrammarRegistry())
        return PaintFixture(system: system, scroll: scroll, window: window, session: session)
    }
}
