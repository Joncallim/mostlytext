import AppKit
@testable import EditorCore
import SwiftUI
import Testing

extension UnwrappedOriginTests {
    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func changingWrapKeepsTheVisibleSelectionThenTheCaretOnScreen(style: NSScroller.Style) async throws {
        let (system, mounted) = mountLongLines(style: style)
        defer { EditorViewRealMountSupport.close(mounted) }
        let source = mounted.document.text
        let view = system.textView
        mounted.window.setContentSize(NSSize(width: 512, height: 534))
        mounted.hostingView.layoutSubtreeIfNeeded()
        let clip = try #require(view.enclosingScrollView?.contentView)
        let selected = NSRange(location: 2208, length: 1)
        system.selectedRange = NSRange(location: 12 * 170, length: 0)
        let host = EditorViewRealMountSupport.self
        try host.press(view, key: 124, text: "\u{F703}", modifiers: [.command, .function, .numericPad])
        try host.press(view, key: 123, text: "\u{F702}", modifiers: [.shift, .function, .numericPad])
        try #require(system.selectedRange == selected && clip.bounds.minX > 0)
        try expectVisible(selected, in: view)

        try await changeWrapping(true, in: mounted, system: system)
        #expect(view.frame.width <= clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right + 1)
        #expect(abs(clip.bounds.minX + clip.contentInsets.left) <= 1)
        try expectVisible(selected, in: view)

        try host.press(view, key: 124, text: "\u{F703}", modifiers: [.function, .numericPad])
        let caret = NSRange(location: 2209, length: 0)
        try expectVisible(caret, in: view)
        try await changeWrapping(false, in: mounted, system: system)
        try expectVisible(caret, in: view)
        #expect(clip.bounds.minX > 0)
        #expect(!system.undoManager.canUndo && system.text == source && mounted.document.text == source)
    }

    @Test func changingWrapKeepsTheFinalInsertionVisible() async throws {
        let source = String(repeating: "body\r\n", count: 56) + String(repeating: "text ", count: 50) + "end"
        let (system, mounted) = mountLongLines(style: .overlay, input: source)
        defer { EditorViewRealMountSupport.close(mounted) }
        let view = system.textView
        let scroll = try #require(view.enclosingScrollView)
        try EditorViewRealMountSupport.press(
            view, key: 125, text: "\u{F701}", modifiers: [.command, .function, .numericPad]
        )
        await system.frameSyncTask?.value
        let range = NSRange(location: source.utf16.count, length: 0)
        for wraps in [false, true, false] {
            if view.isHorizontallyResizable == wraps {
                try await changeWrapping(wraps, in: mounted, system: system) {
                    #expect(system.wrapSelection?.range == range)
                }
            }
            try #require(system.selectedRange == range)
            let clip = scroll.contentView
            let caret = try #require(system.insertionRect(range, in: scroll))
            #expect(caret.height > 0 && caret.midY >= clip.bounds.minY + max(0, clip.contentInsets.top))
            #expect(caret.midY < clip.bounds.maxY - max(0, clip.contentInsets.bottom))
            #expect(caret.minX >= clip.bounds.minX + max(0, clip.contentInsets.left))
            #expect(caret.minX < clip.bounds.maxX - max(0, clip.contentInsets.right))
        }
    }

    @Test func wrappingDoesNotPullTheReaderToAnOffscreenSelection() async throws {
        let (system, mounted) = mountLongLines(style: .overlay)
        defer { EditorViewRealMountSupport.close(mounted) }
        let range = NSRange(location: 5948, length: 1)
        system.selectedRange = range
        system.scrollOffset = 0
        let clip = try #require(system.textView.enclosingScrollView?.contentView)
        try #require(clip.bounds.minY == 0)
        try await changeWrapping(true, in: mounted, system: system)
        #expect(clip.bounds.minY == 0)
        #expect(system.selectedRange == range && !system.undoManager.canUndo)
    }

    @Test func aLiveScrollAfterWrappingWinsOverThePendingReveal() async throws {
        let (system, mounted) = mountLongLines(style: .overlay)
        defer { EditorViewRealMountSupport.close(mounted) }
        let caret = NSRange(location: 12 * 170, length: 0)
        system.selectedRange = caret
        let scroll = try #require(system.textView.enclosingScrollView)
        try expectVisible(caret, in: system.textView)
        try await changeWrapping(true, in: mounted, system: system) {
            #expect(system.wrapSelection != nil)
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 24))
            scroll.reflectScrolledClipView(clip)
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
        }
        #expect(abs(scroll.contentView.bounds.minY - 24) <= 1)
        #expect(system.selectedRange == caret)
    }

    private func changeWrapping(
        _ wraps: Bool, in mounted: EditorViewRealMountSupport.Mounted, system: EditorTextSystem,
        beforeSettling: () -> Void = {}
    ) async throws {
        var config = EditorConfiguration.default
        config.wrapsLines = wraps
        config.scrollsPastEnd = false
        mounted.hostingView.rootView = EditorView(
            text: mounted.document.binding, identity: mounted.identity, configuration: config, store: mounted.store
        )
        mounted.hostingView.layoutSubtreeIfNeeded()
        mounted.window.displayIfNeeded()
        try #require(system.textView.isHorizontallyResizable == !wraps)
        beforeSettling()
        await system.frameSyncTask?.value
        mounted.window.displayIfNeeded()
    }

    private func expectVisible(_ range: NSRange, in view: NSTextView) throws {
        let window = try #require(view.window)
        let clip = try #require(view.enclosingScrollView?.contentView)
        let area = window.convertToScreen(clip.convert(clip.bounds, to: nil))
        let rect = view.firstRect(forCharacterRange: range, actualRange: nil)
        #expect(view.selectedRange() == range)
        #expect(rect.height > 0)
        #expect(rect.minX >= area.minX + clip.contentInsets.left && rect.minX < area.maxX - clip.contentInsets.right)
        #expect(rect.midY >= area.minY + clip.contentInsets.bottom && rect.midY < area.maxY - clip.contentInsets.top)
    }
}
