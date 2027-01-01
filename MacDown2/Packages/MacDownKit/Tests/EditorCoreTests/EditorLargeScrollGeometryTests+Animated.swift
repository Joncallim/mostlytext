import AppKit
@testable import EditorCore
import Testing

extension EditorLargeScrollGeometryTests {
    @Test("A late accessibility read keeps Go to Line on the same numbered row", arguments: [false, true])
    func animatedMiddleRow(scrollPastEnd: Bool) async throws {
        let source = (1 ... 350).map { String(format: "## ROW-%03d-OLD\n\n", $0) }.joined()
        let target = NSRange(location: 2384, length: 0) // ROW-150-OLD, line 299
        let host = EditorViewRealMountSupport.self
        var config = EditorConfiguration.default
        config.scrollsPastEnd = scrollPastEnd
        let mounted = host.mount(
            initialText: source, contentRect: NSRect(x: 0, y: 0, width: 438, height: 517), configuration: config
        )
        defer { host.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let view = system.textView
        let scroll = try #require(system.scrollView)
        try #require(mounted.window.makeFirstResponder(view))
        scroll.layoutSubtreeIfNeeded()
        // Apply the inset at the mounted height, after the initial zero-size attachment.
        system.apply(config)
        system.syncFrameHeightToContent()
        mounted.window.displayIfNeeded()
        let couldUndo = system.undoManager.canUndo
        if scrollPastEnd {
            // Exercise the timed completion as well as the controlled ordering below.
            await withCheckedContinuation { ready in
                system.revealSelection(utf16Range: target, flash: true, animated: true) { ready.resume() }
            }
            try #require(view.textContainerOrigin.y == config.textInsets.height + scroll.frame.height)
        } else {
            await Task.yield()
            view.layoutSubtreeIfNeeded()
            system.layoutManager.textViewportLayoutController.layoutViewport()
            // The initial pane fits fourteen headings with their blank lines.
            system.ensureLayout(for: NSRange(location: 0, length: 224))
            mounted.window.displayIfNeeded()
            try finishJump(to: target, in: system, scroll: scroll, window: mounted.window)
            try #require(view.textContainerOrigin.y == config.textInsets.height)
        }

        // Ask AppKit for the geometry of the preceding text *after* the jump
        // releases ownership. This can replace earlier paragraph estimates.
        _ = view.accessibilityFrame(for: NSRange(location: 0, length: target.location))
        view.layoutSubtreeIfNeeded()
        mounted.window.displayIfNeeded()
        await Task.yield()
        try checkRow(target, in: system, scroll: scroll, window: mounted.window)
        if !scrollPastEnd {
            // The measured paragraph may already look visible on a return
            // jump while AppKit places the accessible insertion one row higher.
            system.selectSingleRange(NSRange(location: 0, length: 0))
            system.scrollOffset = 0
            try finishJump(to: target, in: system, scroll: scroll, window: mounted.window)
            try checkRow(target, in: system, scroll: scroll, window: mounted.window)
            try await checkSidebarResize(target, in: system, scroll: scroll, window: mounted.window)
        }
        #expect(system.selectedRange == target)
        #expect(system.currentLogicalLine == 299)
        #expect(view.string == source)
        #expect(system.undoManager.canUndo == couldUndo)
    }

    private func finishJump(
        to target: NSRange, in system: EditorTextSystem, scroll: NSScrollView, window: NSWindow
    ) throws {
        system.selectSingleRange(target)
        system.ensureLayout(for: target)
        let destination = try #require(system.animationTarget(for: target, in: scroll))
        let jump = EditorCaretJump(range: target, revision: system.editRevision)
        system.pendingCaretJump = jump
        defer { system.pendingCaretJump = nil }
        // Drive the final animation frame directly to control measurement order.
        let stop = system.startAnimation(to: destination, in: scroll, jump: jump, reduceMotion: true) { true }
        try #require(stop != nil)
        window.displayIfNeeded()
        try #require(system.settleCaretJump(jump, in: scroll, final: true))
    }

    private func checkRow(
        _ target: NSRange, in system: EditorTextSystem, scroll: NSScrollView, window: NSWindow
    ) throws {
        let view = system.textView
        let accessibility = view.accessibilityFrame(for: target)
        let native = view.firstRect(forCharacterRange: target, actualRange: nil)
        let clip = scroll.contentView
        let visible = window.convertToScreen(clip.convert(clip.bounds, to: nil))
        for frame in [accessibility, native] {
            #expect(frame.height > 0)
            #expect(frame.minY >= visible.minY - 0.001)
            #expect(frame.maxY <= visible.maxY + 0.001)
        }
        var rows: [(Int, CGFloat)] = []
        system.enumerateVisibleLineFragments { rows.append(($0, $1)) }
        let labels = EditorGutterLayout.labels(for: rows, lineIndex: system.lineIndex)
        for number in [299, 301] {
            let label = try #require(labels.first { $0.lineNumber == number })
            let baseline = label.baselineY + view.textContainerOrigin.y
            #expect(view.visibleRect.minY <= baseline && baseline <= view.visibleRect.maxY)
        }
    }

    @Test("The insertion above a fractional row stays visible after pixel alignment")
    func roundedCaretJump() throws {
        // The 299th line is 298 rows of 19.2 points below the eight-point inset.
        let target = CGRect(x: 13, y: 5729.6, width: 0, height: 19.2)
        var visible = CGRect(x: 0, y: 5721.5, width: 438, height: 517)
        let origin = try #require(EditorCaretJump.correction(for: target, in: visible, includeRowAbove: true))
        for scale: CGFloat in [1, 2] {
            let aligned = (origin.y * scale).rounded() / scale
            #expect(aligned <= target.minY - target.height)
        }
        visible.origin = origin
        #expect(EditorCaretJump.correction(for: target, in: visible, includeRowAbove: true) == nil)
        visible = CGRect(x: 0, y: 5900, width: 438, height: 40)
        visible.origin = try #require(EditorCaretJump.correction(for: target, in: visible, includeRowAbove: true))
        #expect(visible.minY <= target.minY - target.height && target.maxY <= visible.maxY)
        visible = CGRect(x: 0, y: 5900, width: 438, height: 19.6)
        visible.origin = try #require(EditorCaretJump.correction(for: target, in: visible, includeRowAbove: true))
        #expect(visible.minY <= target.minY && target.maxY <= visible.maxY + 0.001)
        // In a pane this short, only a half-point origin can fit the entire insertion.
        visible.origin.y = (visible.origin.y * 2).rounded() / 2
        #expect(visible.minY <= target.minY && target.maxY <= visible.maxY + 0.001)
    }

    @Test("Only a complete, bounded paragraph prefix is measured")
    func boundedJumpLayout() {
        func prefix(_ text: String, at offset: Int, length: Int = 0) -> NSRange? {
            let jump = EditorCaretJump(range: NSRange(location: offset, length: length), revision: 0)
            return jump.precedingParagraphs(in: EditorLineIndex(text: text as NSString))
        }
        let emoji = "🚋\r\n舟\nend"
        #expect(prefix(emoji, at: 0) == nil)
        #expect(prefix(emoji, at: 5) == NSRange(location: 0, length: 4))
        #expect(prefix(emoji, at: 6, length: 2) == nil)
        #expect(prefix(emoji, at: emoji.utf16.count) == nil)
        let many = String(repeating: "\n", count: 385) + "next"
        #expect(prefix(many, at: 384) == NSRange(location: 0, length: 384))
        #expect(prefix(many, at: 385) == nil)
        let wide = String(repeating: "x", count: 4095) + "\n\nnext"
        #expect(prefix(wide, at: 4096) == NSRange(location: 0, length: 4096))
        #expect(prefix(wide, at: 4097) == nil)
    }

    @Test("An intervening manual scroll owns the pane when the final frame arrives")
    func userScrollBeforeLastFrame() throws {
        let host = EditorViewRealMountSupport.self
        let mounted = host.mount(initialText: String(repeating: "A line\n", count: 350))
        defer { host.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let scroll = try #require(system.scrollView)
        let target = NSRange(location: 2100, length: 0)
        system.selectSingleRange(target)
        system.syncFrameHeightToContent()
        let jump = EditorCaretJump(range: target, revision: system.editRevision)
        system.pendingCaretJump = jump
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: 128))
        scroll.reflectScrolledClipView(clip)
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
        let before = clip.bounds
        try #require(before.minY > 0)
        #expect(system.pendingCaretJump == nil)
        #expect(!system.settleCaretJump(jump, in: scroll, final: true))
        let newer = EditorCaretJump(range: target, revision: system.editRevision)
        system.pendingCaretJump = newer
        #expect(!system.settleCaretJump(jump, in: scroll, final: true))
        #expect(system.pendingCaretJump === newer)
        #expect(clip.bounds == before)
        #expect(system.selectedRange == target)
    }
}

extension EditorLargeScrollGeometryTests {
    private func checkSidebarResize(
        _ target: NSRange, in system: EditorTextSystem, scroll: NSScrollView, window: NSWindow
    ) async throws {
        // Hiding the sidebar widened the source pane without changing its height or selection.
        try #require(scroll.frame.size == NSSize(width: 438, height: 517))
        let view = system.textView
        let initial = view.frame.width
        func resize(to width: CGFloat) {
            window.setContentSize(NSSize(width: width, height: 517))
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        for width: CGFloat in [512, 438] {
            resize(to: width)
            await system.frameSyncTask?.value
            window.displayIfNeeded()
            try #require(scroll.frame.width == width)
            try #require(width == 512 ? view.frame.width > initial : view.frame.width == initial)
            try #require(window.firstResponder === view && system.selectedRange == target)
            // Read the accessible insertion before another jump can repair it.
            try checkRow(target, in: system, scroll: scroll, window: window)
        }

        // A wheel scroll during a resize and a reader already away from
        // the caret must both keep their place through the next reflow.
        resize(to: 512)
        try #require(system.wrapSelection != nil)
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 24))
        scroll.reflectScrolledClipView(clip)
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
        await system.frameSyncTask?.value
        #expect(abs(clip.bounds.minY - 24) <= 1)
        resize(to: 438)
        await system.frameSyncTask?.value
        #expect(abs(clip.bounds.minY - 24) <= 1)
    }
}
