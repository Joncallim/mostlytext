import AppKit
@testable import EditorCore
import Testing

/// The order of system layout calls varies with the desktop. Count the
/// requests made by one cold origin read, independent of wall-clock speed.
@MainActor
struct UnwrappedOriginTests {
    private final class Layout: NSTextLayoutManager {
        var requests: [Int] = []

        override func ensureLayout(for range: NSTextRange) {
            if let storage = textContentManager {
                requests.append(storage.offset(from: range.location, to: range.endLocation))
            }
            super.ensureLayout(for: range)
        }
    }

    @Test func readingTheOriginDoesNotLayOutEveryParagraph() {
        let storage = NSTextContentStorage()
        let layout = Layout()
        let container = NSTextContainer()
        layout.textContainer = container
        layout.replace(storage)
        let view = EditorTextView(
            frame: NSRect(x: 0, y: 0, width: 240, height: 100), textContainer: container
        )
        view.isRichText = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = true
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        let limit = CGFloat.greatestFiniteMagnitude
        container.containerSize = NSSize(width: limit, height: limit)
        let line = String(repeating: "Heading ", count: 16)
        view.string = line + "\r\n漢字 👩🏽‍💻\n\n" + line
        for width: CGFloat in [240, 1600] {
            view.frame.size.width = width
            let inset = NSSize(width: 8, height: width == 240 ? 8 : 24)
            view.textContainerInset = inset
            view.invalidateTextContainerOrigin()
            layout.requests.removeAll()
            let origin = view.textContainerOrigin
            #expect(layout.requests.isEmpty)
            #expect(origin == NSPoint(x: inset.width, y: inset.height))
        }
    }

    @Test(arguments: [NSScroller.Style.legacy, .overlay], [0.0, 300.0, 320.0])
    func lastColumnAfterWideUnicodeTextIsReachable(style: NSScroller.Style, offset: CGFloat) async throws {
        let source = "abc\r\n" + String(repeating: "abcdefghij", count: 14) + "漢字 👩🏽‍💻"
        let selection = NSRange(location: source.utf16.count, length: 0)
        let store = EditorTextSystemStore()
        var config = EditorConfiguration.default
        config.wrapsLines = false
        // The app starts at zero. With extra padding the text starts
        // one viewport later. Also start partway through the first line.
        let padding: CGFloat = offset > 0 ? 300 : 0
        config.scrollsPastEnd = padding > 0
        let system = store.system(for: "last", initialText: source, configuration: config)
        system.selectedRange = selection
        system.restoreReadingPosition(EditorViewportSnapshot(selectedRange: selection, scrollOffset: offset))
        try #require(system.isRestoringReadingPosition)
        let mounted = EditorViewRealMountSupport.mount(
            initialText: source, store: store, identity: "last", configuration: config
        )
        defer { EditorViewRealMountSupport.close(mounted) }
        let scroll = try #require(system.textView.enclosingScrollView)
        scroll.scrollerStyle = style
        try #require(scroll.frame.height == 300)
        system.apply(config)
        try #require(system.textView.textContainerInset.height == config.textInsets.height + padding)
        let deadline = ContinuousClock.now + .seconds(4)
        while system.isRestoringReadingPosition, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        mounted.hostingView.layoutSubtreeIfNeeded()
        mounted.window.displayIfNeeded()
        try #require(!system.isRestoringReadingPosition)
        let clip = scroll.contentView
        let actual = system.textView.firstRect(forCharacterRange: selection, actualRange: nil)
        let visible = mounted.window.convertToScreen(clip.convert(clip.bounds, to: nil))
        #expect(abs(clip.bounds.minY - offset) < 1)
        #expect(actual.height > 0)
        #expect(visible.minX + clip.contentInsets.left <= actual.minX)
        #expect(actual.minX < visible.maxX - clip.contentInsets.right)
        #expect(visible.minY <= actual.midY && actual.midY < visible.maxY)
        #expect(system.selectedRange == selection && !system.undoManager.canUndo)
        #expect(system.text.utf8.elementsEqual(source.utf8))
        #expect(mounted.document.text.utf8.elementsEqual(source.utf8))
    }

    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func keyboardInputKeepsTheMovingEndOfALongRowVisible(style: NSScroller.Style) async throws {
        let (system, mounted) = mountLongLines(style: style)
        defer { EditorViewRealMountSupport.close(mounted) }
        let source = mounted.document.text
        let view = system.textView
        let start = 12 * 170 + 93
        let clip = try #require(view.enclosingScrollView?.contentView)
        let initialY = clip.bounds.minY
        system.selectedRange = NSRange(location: start, length: 0)
        try press(view, key: 124, text: "\u{F703}", modifiers: [.function, .numericPad])
        try #require(system.selectedRange == NSRange(location: start + 1, length: 0))
        try checkInsertion(at: start + 1, system: system)
        try press(view, key: 124, text: "\u{F703}", modifiers: [.shift, .function, .numericPad])
        try #require(system.selectedRange == NSRange(location: start + 1, length: 1))
        try checkInsertion(at: start + 2, system: system)
        try press(view, key: 11, text: "b")
        let expected = (source as NSString).replacingCharacters(in: NSRange(location: start + 1, length: 1), with: "b")
        try #require(system.selectedRange == NSRange(location: start + 2, length: 0))
        #expect(mounted.document.text.utf8.elementsEqual(expected.utf8))
        try checkInsertion(at: start + 2, system: system)
        #expect(abs(clip.bounds.minY - initialY) < 1)
        system.undoManager.undo()
        #expect(system.text.utf8.elementsEqual(source.utf8))

        // A queued reveal would pull the user back on the next layout.
        clip.scroll(to: NSPoint(x: 0, y: initialY))
        let afterScroll = clip.bounds.minX
        try await Task.sleep(for: .milliseconds(100))
        mounted.window.displayIfNeeded()
        #expect(clip.bounds.minX == afterScroll)
    }

    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func restoringOneSelectedCharacterRevealsItsVisibleRow(style: NSScroller.Style) async throws {
        let range = NSRange(location: 2208, length: 1)
        let (system, mounted) = mountLongLines(style: style, saved: range)
        defer { EditorViewRealMountSupport.close(mounted) }
        let source = mounted.document.text
        let deadline = ContinuousClock.now + .seconds(4)
        while system.isRestoringReadingPosition, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        mounted.window.displayIfNeeded()
        try #require(!system.isRestoringReadingPosition && system.selectedRange == range)
        try checkInsertion(at: range.location, system: system)
        #expect(!system.undoManager.canUndo)
        #expect(mounted.document.text.utf8.elementsEqual(source.utf8))
    }

    private func mountLongLines(
        style: NSScroller.Style, saved: NSRange? = nil
    ) -> (EditorTextSystem, EditorViewRealMountSupport.Mounted) {
        let letters = String(repeating: "abcdefghijklmnopqrstuvwxyz", count: 6)
        let source = (0 ..< 35).map { String(format: "Line %02d ", $0) + letters + " last\n" }.joined()
        let store = EditorTextSystemStore()
        var config = EditorConfiguration.default
        config.wrapsLines = false
        config.scrollsPastEnd = false
        let system = store.system(for: "row", initialText: source, configuration: config)
        if let saved {
            system.selectedRange = saved
            system.restoreReadingPosition(EditorViewportSnapshot(selectedRange: saved, scrollOffset: 0))
        }
        let mounted = EditorViewRealMountSupport.mount(
            initialText: source, store: store, identity: "row",
            contentRect: NSRect(x: 0, y: 0, width: 376, height: 489), configuration: config
        )
        system.textView.enclosingScrollView?.scrollerStyle = style
        system.apply(config)
        mounted.hostingView.layoutSubtreeIfNeeded()
        mounted.window.displayIfNeeded()
        #expect(mounted.window.makeFirstResponder(system.textView))
        return (system, mounted)
    }

    private func press(
        _ view: NSTextView, key: UInt16, text: String, modifiers: NSEvent.ModifierFlags = []
    ) throws {
        let window = try #require(view.window)
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: key
        ))
        view.keyDown(with: event)
        window.displayIfNeeded()
    }

    private func checkInsertion(at offset: Int, system: EditorTextSystem) throws {
        let view = system.textView
        let window = try #require(view.window)
        let clip = try #require(view.enclosingScrollView?.contentView)
        let bounds = window.convertToScreen(clip.convert(clip.bounds, to: nil))
        let actual = view.firstRect(forCharacterRange: NSRange(location: offset, length: 0), actualRange: nil)
        #expect(actual.height > 0)
        #expect(actual.minX >= bounds.minX + clip.contentInsets.left)
        #expect(actual.minX < bounds.maxX - clip.contentInsets.right)
        #expect(bounds.minY <= actual.midY && actual.midY < bounds.maxY)

        // AppKit returns .zero for a clipped input rect. Also check
        // the actual glyph position in the retained line fragment, so a
        // missing input rect cannot masquerade as a horizontal failure.
        let storage = system.contentStorage
        let start = storage.documentRange.location
        let position = try #require(storage.location(start, offsetBy: offset))
        let fragment = try #require(system.layoutManager.textLayoutFragment(for: position))
        let line = try #require(fragment.textLineFragments.first)
        let base = storage.offset(from: start, to: fragment.rangeInElement.location)
        let index = offset - base
        try #require(NSLocationInRange(index, line.characterRange))
        let point = line.locationForCharacter(at: index)
        let origin = view.textContainerOrigin
        let rect = fragment.layoutFragmentFrame
        let glyph = NSPoint(x: origin.x + rect.minX + point.x, y: origin.y + rect.midY)
        let screen = window.convertPoint(toScreen: view.convert(glyph, to: nil))
        #expect(bounds.minY <= screen.y && screen.y < bounds.maxY)
        #expect(screen.x >= bounds.minX + clip.contentInsets.left)
        #expect(screen.x < bounds.maxX - clip.contentInsets.right)
    }
}
