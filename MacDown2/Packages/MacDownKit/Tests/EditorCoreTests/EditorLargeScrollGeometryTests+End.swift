import AppKit
@testable import EditorCore
import Testing

extension EditorLargeScrollGeometryTests {
    @Test("Typing into the last empty line keeps the entire insertion visible",
          arguments: [NSScroller.Style.legacy, .overlay], [false, true])
    func typingAtVisibleEnd(_ style: NSScroller.Style, settled: Bool) async throws {
        let source = (1 ... 202).map { line in
            let body = switch line {
            case 185: "## Locate here"
            case 187: "Clear marker Q" + String(repeating: "word ", count: 36) + "tail"
            default: "Row \(line)"
            }
            return body + (line.isMultiple(of: 3) ? "\r\n" : "\n")
        }.joined()
        try #require(source.utf8.count == 1773)
        let mounted = try mountEnd(source)
        defer { EditorViewRealMountSupport.close(mounted) }
        let (system, scroll) = try await prepareEnd(mounted, style: style, settled: settled)
        try await verifyEndTyping(system, scroll: scroll, model: mounted.document)

        // A reader can scroll away while leaving the insertion at the end.
        // The same resize must not bring it back into view.
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 600))
        scroll.reflectScrolledClipView(clip)
        let reading = clip.bounds.origin
        try cycleStatusHeight(in: scroll)
        #expect(clip.bounds.origin == reading)
        #expect(system.textView.selectedRange().location == source.utf16.count + 2)
    }

    @Test("The status count cannot hide a selected word on the last row after Undo",
          arguments: ["cell", "same\ncell"], ["", " ", " and some text"])
    func undoAtVisibleEnd(phrase: String, suffix: String) async throws {
        let source = phrase + "\n" + String(repeating: "next\n", count: 60) + phrase + suffix
        let mounted = try mountEnd(source)
        defer { EditorViewRealMountSupport.close(mounted) }
        let (system, scroll) = try await prepareEnd(mounted, style: .overlay, settled: true)
        let edge = source.utf16.count - suffix.utf16.count
        let last = NSRange(location: edge - phrase.utf16.count, length: phrase.utf16.count)
        let finalCharacter = NSRange(location: edge - 1, length: 0)
        system.selectedRange = last
        try #require(system.selectAllOccurrences())
        let matches = system.selectionSet
        try #require(matches.count == 2 && matches.primaryRange == last)
        system.textView.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
        system.undoManager.undo()
        try #require(system.selectionSet == matches && system.text == source)

        let word = try #require(system.insertionRect(finalCharacter, in: scroll))
        let clip = scroll.contentView
        try #require(word.maxY <= clip.bounds.maxY && word.minY >= clip.bounds.minY)
        try cycleStatusHeight(in: scroll)
        let restored = try #require(system.insertionRect(finalCharacter, in: scroll))
        #expect(restored.maxY <= clip.bounds.maxY)
        #expect(system.selectionSet == matches)

        // A new reader position belongs to the reader, even with the
        // same word selected. Neither half of the resize can reclaim it.
        system.scrollOffset = clip.bounds.minY - 80
        let top = clip.bounds.minY
        try #require(clip.bounds.maxY < word.minY)
        try cycleStatusHeight(in: scroll)
        #expect(abs(clip.bounds.minY - top) <= 0.5)
        #expect(system.selectionSet == matches)
    }

    @Test("A height change preserves a focused end even on a page that used to fit",
          arguments: [true, false], [false, true])
    func fittingEnd(_ stillFits: Bool, afterEdit: Bool) async throws {
        let source = String(repeating: "word\n", count: 12) + "last"
        let mounted = try mountEnd(source)
        defer { EditorViewRealMountSupport.close(mounted) }
        let (system, scroll) = try await prepareEnd(mounted, style: .overlay, settled: true)
        let view = system.textView
        let clip = scroll.contentView
        let end = try #require(system.insertionRect(view.selectedRange(), in: scroll))
        let prior = clip.bounds
        print("SHORT_BEFORE \(view.frame) \(end) \(prior)")
        try #require(view.frame.maxY <= prior.height && end.maxY <= prior.maxY)
        let desired = ceil(end.maxY) + (stillFits ? 85 : -5)
        if afterEdit {
            view.insertText("q", replacementRange: NSRange(location: NSNotFound, length: 0))
            try #require(system.text == source + "q")
        }
        try resize(scroll, height: desired)
        system.syncFrameHeightToContent()
        let caret = try #require(system.insertionRect(view.selectedRange(), in: scroll))
        print("SHORT_AFTER \(view.frame) \(caret) \(clip.bounds)")
        #expect(caret.minY >= clip.bounds.minY && caret.maxY <= clip.bounds.maxY)
        if stillFits {
            #expect(clip.bounds.origin == prior.origin)
        }
    }

    @Test("A transient height change cannot reclaim the bottom from a reader",
          arguments: [false, true])
    func readerAtEnd(_ newerScroll: Bool) async throws {
        let source = String(repeating: "word\n", count: 60) + "last"
        let mounted = try mountEnd(source)
        defer { EditorViewRealMountSupport.close(mounted) }
        let (system, scroll) = try await prepareEnd(mounted, style: .overlay, settled: true)
        let clip = scroll.contentView
        let caret = try #require(system.insertionRect(system.selectedRange, in: scroll))
        try #require(clip.bounds.maxY >= caret.maxY)
        if !newerScroll {
            system.scrollOffset = clip.bounds.minY - 45
            try #require(clip.bounds.maxY < caret.minY)
        }
        let start = clip.bounds.origin
        try resize(scroll, height: 582)
        let grown = clip.bounds
        let reader = ResizeReader(system)
        if newerScroll {
            clip.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                reader, selector: #selector(ResizeReader.read(_:)), name: NSView.frameDidChangeNotification,
                object: clip
            )
        }
        defer { NotificationCenter.default.removeObserver(reader) }
        try resize(scroll, height: 518)
        print("READER \(start) \(grown) \(String(describing: reader.requested)) \(clip.bounds)")
        if newerScroll {
            let requested = try #require(reader.requested)
            // AppKit can resize in stages (582 to 550 to 518 here).
            // Require the command at the final size, before any automatic
            // move that would have brought the insertion back into view.
            try #require(requested.y + clip.bounds.height < caret.maxY)
            #expect(clip.bounds.origin == requested)
        } else {
            #expect(abs(clip.bounds.minY - start.y) <= 0.5)
            #expect(clip.bounds.maxY < caret.minY)
        }
    }

    @Test("A reader remains at the same row across intermediate height limits",
          arguments: [false, true])
    func steppedEnd(_ fits: Bool) async throws {
        let source = String(repeating: "word\n", count: fits ? 25 : 60) + "last"
        let mounted = try mountEnd(source)
        defer { EditorViewRealMountSupport.close(mounted) }
        let (system, scroll) = try await prepareEnd(mounted, style: .overlay, settled: true)
        let clip = scroll.contentView
        let end = try #require(system.insertionRect(system.selectedRange, in: scroll))
        let last = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: 200)).maxY
        system.scrollOffset = last - 550
        let start = clip.bounds.origin
        try #require(start.y > 0 && clip.bounds.maxY < end.maxY)
        if fits {
            try resize(scroll, height: 630)
            try resize(scroll, height: 680)
            try resize(scroll, height: 630)
        } else {
            try resize(scroll, height: 582)
            system.textView.setSelectedRange(system.textView.selectedRange())
        }
        try resize(scroll, height: 550)
        let middle = clip.bounds
        try resize(scroll, height: 518)
        print("STEPPED \(start) \(middle) \(clip.bounds)")
        #expect(abs(clip.bounds.minY - start.y) <= 0.5)
        #expect(clip.bounds.maxY < end.maxY)
    }

    @MainActor
    private final class ResizeReader: NSObject {
        let system: EditorTextSystem
        var requested: NSPoint?

        init(_ system: EditorTextSystem) {
            self.system = system
        }

        @objc func read(_ notification: Notification) {
            guard requested == nil, let clip = notification.object as? NSClipView,
                  clip.bounds.height == 518 else { return }
            requested = clip.bounds.origin
            system.scrollOffset = clip.bounds.minY
        }
    }

    private func mountEnd(_ source: String) throws -> EditorViewRealMountSupport.Mounted {
        var config = EditorConfiguration.default
        config.scrollsPastEnd = false
        config.font = try #require(NSFont(name: "Menlo", size: 16))
        return EditorViewRealMountSupport.mount(
            initialText: source, contentRect: NSRect(x: 0, y: 0, width: 438, height: 518),
            configuration: config
        )
    }

    private func prepareEnd(
        _ mounted: EditorViewRealMountSupport.Mounted, style: NSScroller.Style, settled: Bool
    ) async throws -> (EditorTextSystem, NSScrollView) {
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let scroll = try #require(system.textView.enclosingScrollView)
        try #require(mounted.window.makeFirstResponder(system.textView))
        scroll.scrollerStyle = style
        scroll.tile()
        system.syncFrameHeightToContent()
        // The first jump can arrive immediately after the scroller changes
        // the wrapping width, or later in an already displayed editor.
        if settled {
            await system.frameSyncTask?.value
            scroll.layoutSubtreeIfNeeded()
            mounted.window.displayIfNeeded()
        }
        let end = NSRange(location: mounted.document.text.utf16.count, length: 0)
        await withCheckedContinuation { done in
            system.revealSelection(utf16Range: end, flash: false, animated: true) { done.resume() }
        }
        return (system, scroll)
    }

    /// In split view, computing the status counts gives the scroll view
    /// an extra 17 points before the second row returns. Use both real
    /// viewport heights from the window trace and let AppKit tile them.
    private func cycleStatusHeight(in scroll: NSScrollView) throws {
        try resize(scroll, height: 535)
        try resize(scroll, height: 518)
    }

    private func resize(_ scroll: NSScrollView, height: CGFloat) throws {
        let window = try #require(scroll.window)
        window.setContentSize(NSSize(width: 438, height: height))
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        try #require(scroll.contentView.bounds.height == height)
    }

    private func verifyEndTyping(
        _ system: EditorTextSystem,
        scroll: NSScrollView,
        model: EditorViewRealMountSupport.Document
    ) async throws {
        let view = system.textView
        var expected = model.text
        await system.frameSyncTask?.value
        scroll.layoutSubtreeIfNeeded()
        let before = try #require(system.insertionRect(view.selectedRange(), in: scroll))
        let clip = scroll.contentView.bounds
        print("END_BEFORE \(before) clip=\(clip) frame=\(view.frame)")
        try #require(before.maxY <= clip.maxY && before.minY >= clip.minY)
        for character in ["z", "q"] {
            view.insertText(character, replacementRange: NSRange(location: NSNotFound, length: 0))
            expected += character
            try cycleStatusHeight(in: scroll)
            await system.frameSyncTask?.value
            scroll.layoutSubtreeIfNeeded()
            view.window?.displayIfNeeded()
            let caret = try #require(system.insertionRect(view.selectedRange(), in: scroll))
            let visible = scroll.contentView.bounds
            print("END_TYPE \(caret) clip=\(visible) frame=\(view.frame)")
            #expect(view.string.utf8.elementsEqual(expected.utf8))
            #expect(model.text.utf8.elementsEqual(expected.utf8))
            #expect(view.selectedRange() == NSRange(location: expected.utf16.count, length: 0))
            #expect(caret.minY >= visible.minY && caret.maxY <= visible.maxY)
        }
    }
}
