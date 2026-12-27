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
}
