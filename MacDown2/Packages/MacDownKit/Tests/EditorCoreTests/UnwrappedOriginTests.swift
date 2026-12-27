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
}
