import AppKit
@testable import EditorCore
@testable import Highlighting
import Testing

extension MarkdownViewportSessionTests {
    @Test func losingOwnershipInsideDeferredLayoutCannotLaunchAnOldParse() async throws {
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: "# Heading\n\nbody\n",
                                      configuration: .default)
        let scroll = ViewportReadCounter(frame: .zero)
        system.scrollView = scroll
        let storage = try #require(system.textView.textStorage)
        let session = MarkdownViewportSession(textSystem: system, registry: GrammarRegistry())
        let gate = HighlightingStorageGate()
        gate.install(on: storage)
        defer {
            scroll.onNextRead = nil
            session.tearDown()
            gate.uninstall(from: storage)
        }
        gate.didProcessCharacterEditWithGeometry = { range, delta, _ in
            session.didEdit(range: range, delta: delta, postSource: storage.mutableString)
        }
        session.begin()
        await session.waitForPendingParse()
        let parses = session.fullParseCount
        storage.replaceCharacters(in: NSRange(location: 12, length: 0), with: "x")
        var invalidated = false
        scroll.onNextRead = {
            invalidated = true
            session.tearDown()
        }
        await session.waitForPendingParse()
        #expect(invalidated)
        #expect(session.fullParseCount == parses)
        #expect(session.localParseCount == 0)
        #expect(session.pendingParseForTesting == nil)
        #expect(storage.string == "# Heading\n\nbxody\n")
    }

    @Test func equalLengthEditsBeforeLayoutPublishOnlyTheLatestRevision() async throws {
        let fixture = makePaintFixture()
        let session = fixture.session
        let storage = try #require(fixture.system.textView.textStorage)
        let gate = HighlightingStorageGate()
        gate.install(on: storage)
        defer {
            session.tearDown()
            gate.uninstall(from: storage)
            fixture.window.close()
        }
        gate.didProcessCharacterEditWithGeometry = { range, delta, _ in
            session.didEdit(range: range, delta: delta, postSource: storage.mutableString)
        }
        session.begin()
        await session.waitForPendingParse()
        let initial = storage.string
        let count = session.fullParseCount
        let emphasis = (initial as NSString).range(of: "**bold**")
        storage.replaceCharacters(in: NSRange(location: emphasis.location + 2, length: 4), with: "word")
        storage.replaceCharacters(in: emphasis, with: "`strong`")
        #expect(session.visibleTokens().isEmpty)
        await session.waitForPendingParse()
        #expect(storage.string == initial.replacingOccurrences(of: "**bold**", with: "`strong`"))
        #expect(session.localParseCount == 0)
        #expect(session.fullParseCount == count + 1)
        try expectCurrentTokens(session, system: fixture.system, registry: GrammarRegistry())
    }

    @Test func onlyTheSessionSchedulesTheRedrawAfterAStorageEdit() async throws {
        let hold = AsyncStream<Void>.makeStream()
        let fixture = makePaintFixture(holdingEdits: hold.stream)
        let session = fixture.session
        let system = fixture.system
        let painter = MarkdownViewportPainter(textSystem: system, session: session) { _ in
            [.foregroundColor: NSColor.systemRed]
        }
        let storage = try #require(system.textView.textStorage)
        let gate = HighlightingStorageGate()
        gate.install(on: storage)
        defer {
            hold.continuation.finish()
            gate.uninstall(from: storage)
            session.tearDown()
            painter.tearDown()
            fixture.window.close()
        }
        session.begin()
        await session.waitForPendingParse()
        painter.paintVisible()
        let visible = try #require(system.visibleUTF16Range)
        try #require(hasRedRenderingAttributes(system.textView, in: visible))
        try #require(!painter.refreshScheduled)
        let readback = PresentationNotificationReadback()
        let observer = readback.observe(storage)
        defer { NotificationCenter.default.removeObserver(observer) }
        session.onPublication = { painter.refreshAfterPublication($0) }
        gate.didProcessCharacterEditWithGeometry = { range, delta, _ in
            session.didEdit(range: range, delta: delta, postSource: storage.mutableString)
            painter.didEdit(newRange: range, delta: delta)
        }

        storage.replaceCharacters(in: NSRange(location: 3, length: 0), with: "x")
        // Still on the storage turn. A second request here can run ahead
        // of an already completed parse and invalidate the layout twice.
        #expect(!painter.refreshScheduled)
        for _ in 0 ..< 100 where readback.ranges.isEmpty {
            await Task.yield()
        }
        try #require(readback.ranges.count == 1)
        #expect(session.visibleTokens().isEmpty)
        #expect(!hasRedRenderingAttributes(system.textView, in: visible))
        #expect(painter.validationPassCount == 2)
        hold.continuation.finish()
        await session.waitForPendingParse()
        #expect(readback.ranges.count == 2)
        #expect(painter.validationPassCount == 3)
        #expect(hasRedRenderingAttributes(system.textView, in: visible))
        #expect(storage.string.hasPrefix("# Hxeading"))
        try expectCurrentTokens(session, system: system, registry: GrammarRegistry())
    }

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
        try await waitForViewportWork(while: painter.hasPendingCoverageCheck)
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

    @Test func settledJumpDuringMeasurementOwnsTheActualRedraw() async throws {
        let fixture = makePaintFixture()
        let session = fixture.session
        let scroll = fixture.scroll
        let system = fixture.system
        let painter = MarkdownViewportPainter(textSystem: system, session: session) { _ in
            [.foregroundColor: NSColor.systemRed]
        }
        defer {
            scroll.onNextRead = nil
            painter.tearDown()
            session.tearDown()
            fixture.window.close()
        }
        session.begin()
        await session.waitForPendingParse()
        let first = try #require(system.visibleUTF16Range)
        let storage = try #require(system.textView.textStorage)
        let readback = PresentationNotificationReadback()
        let observer = readback.observe(storage)
        defer { NotificationCenter.default.removeObserver(observer) }
        painter.refreshAfterPublication(.parsed)
        try #require(painter.hasPendingCoverageCheck)
        let clip = scroll.contentView
        clip.postsBoundsChangedNotifications = false
        clip.setBoundsOrigin(NSPoint(x: 0, y: 550))
        let second = try #require(system.visibleUTF16Range)
        try #require(NSIntersectionRange(first, second).length == 0)
        // A jump can settle inside the view lookup for a paint already
        // under way. The coverage check and queued jump task both run later.
        var queued = false
        scroll.onNextRead = {
            painter.scheduleJumpRefresh()
            queued = painter.jumpTicket != nil
        }
        painter.paintVisible()
        try #require(queued && painter.refreshScheduled)
        try #require(readback.ranges == [first, second])
        #expect(painter.jumpTicket == nil)
        try await waitForViewportWork(while: painter.hasPendingCoverageCheck || painter.refreshScheduled)
        #expect(!painter.hasPendingCoverageCheck && !painter.refreshScheduled)
        #expect(readback.ranges == [first, second])
        #expect(system.visibleUTF16Range == second)
    }

    private struct PaintFixture {
        let system: EditorTextSystem
        let scroll: ViewportReadCounter
        let window: NSWindow
        let session: MarkdownViewportSession
    }

    private func makePaintFixture(holdingEdits hold: AsyncStream<Void>? = nil) -> PaintFixture {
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

        let session = MarkdownViewportSession(textSystem: system, registry: GrammarRegistry()) { input, registry in
            if let hold, input != source {
                for await _ in hold {
                    break
                }
            }
            return try await MarkdownViewportParseQueue.shared.snapshot(source: input, registry: registry)
        }
        return PaintFixture(system: system, scroll: scroll, window: window, session: session)
    }
}
