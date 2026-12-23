import AppKit
@testable import EditorCore
import SwiftUI
import Testing

extension EditorLargeScrollGeometryTests {
    /// Find selected the final match while the scroll view clamped hundreds of
    /// lines earlier. This source is well below the whole-document estimate.
    @Test("A wrapped document exposes its tail to both the scrollbar and navigation",
          arguments: WrappedJourney.allCases)
    private func measuredDocumentReachesItsTailAndReleasesOldHeight(_ journey: WrappedJourney) async throws {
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
        try await verifyWrappedDocument(source, journey: journey, target: (source as NSString).range(of: "zebra"))
    }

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
        let model = WrappedSource(source)
        let identity = UUID().uuidString
        let store = EditorTextSystemStore()
        var config = EditorConfiguration.default
        config.scrollsPastEnd = false
        config.font = try #require(NSFont(name: "Menlo", size: 16))
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: config, store: store
        ))
        let frame = NSRect(x: 0, y: 0, width: 438, height: 518)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let scroll = try #require(system.textView.enclosingScrollView)
        try #require(window.makeFirstResponder(system.textView))
        scroll.scrollerStyle = style
        scroll.tile()
        system.syncFrameHeightToContent()
        // The first jump can arrive immediately after the scroller changes
        // the wrapping width, or later in an already displayed editor.
        if settled {
            await system.frameSyncTask?.value
            scroll.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        let end = NSRange(location: source.utf16.count, length: 0)
        await withCheckedContinuation { done in
            system.revealSelection(utf16Range: end, flash: false, animated: true) { done.resume() }
        }
        try await verifyEndTyping(system, scroll: scroll, model: model)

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

    /// In split view, computing the status counts gives the scroll view
    /// an extra 17 points before the second row returns. Use both real
    /// viewport heights from the window trace and let AppKit tile them.
    private func cycleStatusHeight(in scroll: NSScrollView) throws {
        let window = try #require(scroll.window)
        for height: CGFloat in [535, 518] {
            window.setContentSize(NSSize(width: 438, height: height))
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try #require(scroll.contentView.bounds.height == height)
        }
    }

    private func verifyEndTyping(_ system: EditorTextSystem, scroll: NSScrollView, model: WrappedSource) async throws {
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

    private enum WrappedJourney: CaseIterable, Sendable {
        case manual
        case find
        case narrowFind
        case reflowDuringFind
        case trailingFragment
        case changedLayout
        case interrupted
        case interruptedFind
    }

    private func verifyWrappedDocument(_ source: String, journey: WrappedJourney, target: NSRange) async throws {
        let model = WrappedSource(source)
        let identity = UUID().uuidString
        let store = EditorTextSystemStore()
        var configuration = EditorConfiguration.default
        configuration.scrollsPastEnd = journey == .trailingFragment
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: configuration, store: store, onLayoutChange: { model.didLayout?() }
        ))
        let width: CGFloat = journey == .narrowFind ? 298 : 440
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 230),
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
        switch journey {
        case .manual:
            try await verifyManual(system, scroll: scroll, target: target)
        case .find, .narrowFind:
            try await verifyFind(system, scroll: scroll, target: target)
        case .reflowDuringFind:
            try await verifyFind(system, scroll: scroll, target: target, change: {
                var larger = EditorConfiguration.default
                larger.scrollsPastEnd = false
                larger.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
                system.apply(larger)
                window.contentView?.layoutSubtreeIfNeeded()
                system.syncFrameHeightToContent()
            })
        case .trailingFragment:
            try await verifyLowerEdge(system, scroll: scroll, target: target)
        case .changedLayout:
            try await verifyResizing(system, window: window, scroll: scroll, target: target)
        case .interrupted, .interruptedFind:
            try await verifySupersession(system, model: model, target: target, find: journey == .interruptedFind)
        }
        #expect(system.text.utf8.elementsEqual(source.utf8))
        model.text = "short\n"
        system.setText(model.text)
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        #expect(system.textView.frame.height < height / 2)
    }

    private func verifyManual(_ system: EditorTextSystem, scroll: NSScrollView, target: NSRange) async throws {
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
    }

    private func verifyFind(
        _ system: EditorTextSystem, scroll: NSScrollView, target: NSRange, change: (() -> Void)? = nil
    ) async throws {
        await withCheckedContinuation { finished in
            system.revealSelection(utf16Range: target, flash: false, animated: true) { finished.resume() }
            change?()
        }
        #expect(system.selectedRange == target)
        let caret = try #require(system.insertionRect(target, in: scroll))
        if change != nil {
            // The last two empty rows must have separate line numbers
            // after a font change while Find moves the selection.
            var gutter: [(offset: Int, y: CGFloat)] = []
            system.enumerateVisibleLineFragments { gutter.append(($0, $1)) }
            let last = Array(gutter.suffix(3))
            let length = system.lineIndex.utf16Length
            try #require(last.map(\.offset) == [length - 15, length - 1, length])
            let ordinary = last[1].y - last[0].y
            let trailing = last[2].y - last[1].y
            #expect(ordinary > 0 && abs(ordinary - trailing) < 1)
            let required = last[2].y + system.textView.textContainerInset.height
            let reachable = system.textView.bounds.maxY
            let extra = system.visibleTrailingHeight
            print("FINAL_EXTRA edge=\(String(describing: extra))")
            if let extra {
                #expect(reachable >= extra + system.textView.textContainerInset.height)
            }
            #expect(reachable >= required, "The last line number must fit inside the document frame")
            print(
                "FINAL_BASELINE row=\(last[2].y) origin=\(system.textView.textContainerInset.height) end=\(reachable)"
            )
            // In the ordinary window TextKit shortened this document
            // by most of a row *after* the final jump callback.
            system.textView.setFrameSize(NSSize(width: system.textView.frame.width, height: required - ordinary / 4))
            scroll.layoutSubtreeIfNeeded()
            let afterResize = system.textView.bounds.maxY
            #expect(afterResize >= required, "Late resize clipped the final number after Find finished")
            print("LATE_RESIZE baseline=\(required) after=\(afterResize)")
        }
        let bounds = scroll.contentView.bounds
        print("FIND clip=\(bounds) caret=\(caret) frame=\(system.textView.frame)")
        #expect(caret.minY >= bounds.minY)
        #expect(caret.maxY <= bounds.maxY)
        let visible = try await visibleTail(system: system, scroll: scroll, tail: target)
        #expect(visible.map { NSIntersectionRange($0, target) == target } == true, "Find must show its selection")
    }

    private func verifyLowerEdge(_ system: EditorTextSystem, scroll: NSScrollView, target: NSRange) async throws {
        system.scrollToVisible(utf16Range: target)
        let clip = scroll.contentView
        try await Task.sleep(for: .milliseconds(180))
        let end = system.textView.string.utf16.count
        let last = try #require(system.layoutFragmentFrame(atUTF16Location: end - 1))
        for below in [1.0, 10.0, last.height - 4, last.height + 1] {
            clip.scroll(to: CGPoint(x: clip.bounds.minX, y: last.minY + below - clip.bounds.height))
            scroll.reflectScrolledClipView(clip)
            scroll.layoutSubtreeIfNeeded()
            let resolved = system.visibleUTF16Range
            print("LOWER_EDGE \(last) bottom=\(clip.bounds.maxY) range=\(String(describing: resolved))")
            #expect(resolved.map { NSIntersectionRange($0, target) == target } == true)
            #expect(resolved.map { NSMaxRange($0) } == end)
        }
    }

    private func verifyResizing(
        _ system: EditorTextSystem, window: NSWindow, scroll: NSScrollView, target: NSRange
    ) async throws {
        var config = EditorConfiguration.default
        config.scrollsPastEnd = false
        config.font = .monospacedSystemFont(ofSize: 24, weight: .regular)
        system.apply(config)
        window.contentView?.layoutSubtreeIfNeeded()
        system.scheduleFrameHeightSync()
        await system.frameSyncTask?.value
        let tall = system.textView.frame.height
        config.font = EditorConfiguration.default.font
        system.apply(config)
        window.contentView?.layoutSubtreeIfNeeded()
        system.scheduleFrameHeightSync()
        await system.frameSyncTask?.value
        let narrow = system.textView.frame.height
        #expect(narrow < tall * 0.75)
        let width = system.textView.frame.width
        window.setContentSize(NSSize(width: 910, height: 230))
        window.contentView?.layoutSubtreeIfNeeded()
        system.scheduleFrameHeightSync()
        await system.frameSyncTask?.value
        try #require(system.textView.frame.width > width)
        print("WRAPPED tall=\(tall) narrow=\(narrow) wide=\(system.textView.frame.height)")
        #expect(system.textView.frame.height < narrow)
        window.setContentSize(NSSize(width: 440, height: 230))
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(system.textView.frame.width <= width)
        try await verifyFind(system, scroll: scroll, target: target)
    }

    private func verifySupersession(
        _ system: EditorTextSystem, model: WrappedSource, target: NSRange, find: Bool
    ) async throws {
        system.textView.frame.size.height = 230
        var interrupted = false
        model.didLayout = {
            guard system.textView.frame.height > 230 else { return }
            model.didLayout = nil
            interrupted = true
            system.scrollOffset = 0
        }
        defer { model.didLayout = nil }
        if find {
            let before = system.selectedRange
            await withCheckedContinuation { finished in
                system.revealSelection(utf16Range: target, flash: false, animated: true) { finished.resume() }
            }
            #expect(system.selectedRange == before)
            #expect(system.pendingCaretJump == nil)
        } else {
            system.scrollToVisible(utf16Range: target)
        }
        try #require(interrupted)
        #expect(system.scrollOffset < 100)
        #expect(system.sourceReveal == nil)
    }
}

@MainActor
private final class WrappedSource {
    var text: String
    var didLayout: (() -> Void)?

    init(_ text: String) {
        self.text = text
    }
}
