import AppKit
@testable import EditorCore
import SwiftUI
import Testing

extension EditorLargeScrollGeometryTests {
    /// Find selected the final match while the scroll view clamped hundreds of
    /// lines earlier. This source is well below the whole-document estimate.
    @Test("A wrapped document exposes its tail to both the scrollbar and navigation")
    func measuredDocumentReachesItsTailAndReleasesOldHeight() async throws {
        let block = """
        # Heading with `code`

        Some *emphasis*, **strong** text and a [link](https://example.com) here.

        - list item one with `inline`
        - list item two

        > a quote with **bold**

        ```
        fenced code line
        ```


        """
        let source = "```javascript\r\nlet key = 'canary';\r\n```\r\n\r\n# second canary 😀\r\n\r\n"
            + String(repeating: block, count: 253) + "\n## Tail zebra\n\n"
        try #require(source.utf8.count == 49418)
        try #require(source.utf16.count < ContentHeightMeter.estimationThreshold)
        try await verifyWrappedDocument(source, target: (source as NSString).range(of: "zebra"))
    }

    private func verifyWrappedDocument(_ source: String, target: NSRange) async throws {
        let model = WrappedSource(source)
        let identity = UUID().uuidString
        let store = EditorTextSystemStore()
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: .default, store: store
        ))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 230),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let scroll = try #require(system.textView.enclosingScrollView)
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        let height = system.textView.frame.height
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: height - clip.bounds.height))
        scroll.reflectScrolledClipView(clip)
        let manual = try await visibleTail(system: system, scroll: scroll, tail: target)
        #expect(manual.map { NSIntersectionRange($0, target) == target } == true, "Scrollbar must reach the last match")

        let first = NSRange(location: 0, length: 3)
        system.revealSelection(utf16Range: first, flash: false)
        system.scrollToVisible(utf16Range: target)
        let revealed = try await visibleTail(system: system, scroll: scroll, tail: target)
        #expect(revealed.map { NSIntersectionRange($0, target) == target } == true, "Requested match must be visible")
        #expect(system.selectedRange == first)
        #expect(system.text.utf8.elementsEqual(source.utf8))

        model.text = "short\n"
        system.setText(model.text)
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        #expect(system.textView.frame.height < height / 2)
    }
}

@MainActor
private final class WrappedSource {
    var text: String
    init(_ text: String) {
        self.text = text
    }
}
