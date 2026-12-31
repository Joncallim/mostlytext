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
        await system.frameSyncTask?.value
        mounted.window.displayIfNeeded()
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

    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func historyKeepsThePrimaryVisibleOnAnUnwrappedRow(style: NSScroller.Style) async throws {
        let (system, mounted) = mountLongLines(style: style)
        defer { EditorViewRealMountSupport.close(mounted) }
        let source = mounted.document.text
        let first = NSRange(location: 0, length: 4)
        let last = NSRange(location: 2205, length: 4)
        try #require((source as NSString).substring(with: last) == "last")
        let before = EditorSelectionSet(ranges: [first, last], primaryIndex: 1)
        let edited = NSMutableString(string: source)
        edited.replaceCharacters(in: last, with: "Z")
        edited.replaceCharacters(in: first, with: "Z")
        let after = EditorSelectionSet(
            ranges: [NSRange(location: 1, length: 0), NSRange(location: 2203, length: 0)],
            primaryIndex: 1
        )
        system.selectionSet = before
        try #require(system.selectionSet == before)
        try press(system.textView, key: 6, text: "Z", modifiers: .shift)
        await system.frameSyncTask?.value
        mounted.window.displayIfNeeded()
        try #require(system.selectionSet == after && system.text.utf8.elementsEqual((edited as String).utf8))
        try checkInsertion(at: after.primaryRange.location, system: system)

        system.undoManager.undo()
        await system.frameSyncTask?.value
        mounted.window.displayIfNeeded()
        try #require(system.selectionSet == before && system.text.utf8.elementsEqual(source.utf8))
        try checkInsertion(at: last.location, system: system)

        system.undoManager.redo()
        await system.frameSyncTask?.value
        mounted.window.displayIfNeeded()
        try #require(system.selectionSet == after && system.text.utf8.elementsEqual((edited as String).utf8))
        try checkInsertion(at: after.primaryRange.location, system: system)
    }

    private func mountLongLines(
        style: NSScroller.Style, saved: NSRange? = nil, input: String? = nil
    ) -> (EditorTextSystem, EditorViewRealMountSupport.Mounted) {
        let letters = String(repeating: "abcdefghijklmnopqrstuvwxyz", count: 6)
        let source = input ?? (0 ..< 35).map { String(format: "Line %02d ", $0) + letters + " last\n" }.joined()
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
        try EditorViewRealMountSupport.press(view, key: key, text: text, modifiers: modifiers)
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

extension UnwrappedOriginTests {
    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func extendingAcrossTheAnchorFollowsTheNewEnd(style: NSScroller.Style) throws {
        let (system, mounted) = mountLongLines(style: style)
        defer { EditorViewRealMountSupport.close(mounted) }
        let anchor = 12 * 170 + 93
        let view = system.textView
        system.selectedRange = NSRange(location: anchor, length: 0)
        try press(view, key: 123, text: "\u{F702}", modifiers: [.shift, .function, .numericPad])
        try #require(system.selectedRange == NSRange(location: anchor - 1, length: 1))
        try checkInsertion(at: anchor - 1, system: system)
        try press(view, key: 124, text: "\u{F703}", modifiers: [.option, .shift, .function, .numericPad])
        // Either endpoint may remain anchored, but this word ends
        // at the same column in both cases.
        let range = system.selectedRange
        try #require(range.location == anchor - 1 || range.location == anchor)
        try #require(NSMaxRange(range) == anchor + 71)
        try checkInsertion(at: anchor + 71, system: system)
        #expect(!system.undoManager.canUndo)
    }

    @Test func aNewUpperEndCanMoveBeyondThePreviousAnchor() throws {
        let (system, mounted) = mountLongLines(style: .legacy)
        defer { EditorViewRealMountSupport.close(mounted) }
        let view = try #require(system.textView as? EditorTextView)
        view.setSelectedRange(NSRange(location: 8, length: 1))
        let pending = try #require(KeyboardColumnMove(view))
        view.setSelectedRange(NSRange(location: 9, length: 128))
        pending.reveal(in: view)
        try checkInsertion(at: 137, system: system)
    }

    @Test(arguments: [0, 2, 65539])
    func aVisibleRowCanExceedTheViewportWalkLimit(prefixLength: Int) throws {
        let prefix = prefixLength == 0 ? "" : String(repeating: "y", count: prefixLength - 1) + "\n"
        let row = prefix + String(repeating: "x", count: 65537)
        let (system, mounted) = mountLongLines(style: .legacy, input: row)
        defer { EditorViewRealMountSupport.close(mounted) }
        let start = prefixLength + 120
        system.selectedRange = NSRange(location: start, length: 0)
        try press(system.textView, key: 124, text: "\u{F703}", modifiers: [.function, .numericPad])
        try #require(system.selectedRange == NSRange(location: start + 1, length: 0))
        try checkInsertion(at: start + 1, system: system)
        #expect(!system.undoManager.canUndo && system.text == row)
    }

    @Test func aReversedSelectionSpansTheWholeGrapheme() async throws {
        let prefix = "e\u{301}\r\n" + String(repeating: "abcd", count: 35)
        let cluster = "👩🏽‍💻"
        let row = prefix + cluster + "z\r\n"
        let (system, mounted) = mountLongLines(style: .overlay, input: row)
        defer { EditorViewRealMountSupport.close(mounted) }
        let offset = prefix.utf16.count
        system.selectedRange = NSRange(location: offset + cluster.utf16.count, length: 0)
        try press(system.textView, key: 123, text: "\u{F702}", modifiers: [.shift, .function, .numericPad])
        try #require(system.selectedRange == NSRange(location: offset, length: cluster.utf16.count))
        await system.frameSyncTask?.value
        try checkInsertion(at: offset, system: system)
        #expect(system.text.utf8.elementsEqual(row.utf8) && !system.undoManager.canUndo)
    }

    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func documentCommandsRevealBothAxesWithoutEditing(style: NSScroller.Style) async throws {
        let source = String(repeating: "body\r\n", count: 56) + String(repeating: "text ", count: 50) + "end"
        let (system, mounted) = mountLongLines(style: style, input: source)
        defer { EditorViewRealMountSupport.close(mounted) }
        let scroll = try #require(system.textView.enclosingScrollView)
        for toStart in [false, true] {
            try press(system.textView, key: toStart ? 126 : 125, text: toStart ? "\u{F700}" : "\u{F701}",
                      modifiers: [.command, .function, .numericPad])
            await system.frameSyncTask?.value
            mounted.window.displayIfNeeded()
            let offset = toStart ? 0 : source.utf16.count
            let range = NSRange(location: offset, length: 0)
            try #require(system.selectedRange == range)
            // The final insertion comes after the last glyph. Check both.
            try checkInsertion(at: toStart ? 0 : offset - 1, system: system)
            let caret = try #require(system.insertionRect(range, in: scroll))
            let bounds = scroll.contentView.bounds
            let insets = scroll.contentView.contentInsets
            #expect(caret.height > 0 && caret.minY >= bounds.minY + max(0, insets.top))
            #expect(caret.maxY <= bounds.maxY - max(0, insets.bottom))
            #expect(caret.minX >= bounds.minX + max(0, insets.left))
            #expect(caret.minX < bounds.maxX - max(0, insets.right))
            #expect(system.text.utf8.elementsEqual(source.utf8))
            #expect(!system.undoManager.canUndo)
        }
    }

    @Test(arguments: [true, false], [true, false])
    func aReplacementOrWheelEventSupersedesTheOriginalKey(replace: Bool, documentMove: Bool) throws {
        let (system, mounted) = mountLongLines(style: .legacy)
        defer { EditorViewRealMountSupport.close(mounted) }
        let view = try #require(system.textView as? EditorTextView)
        let scroll = try #require(view.enclosingScrollView)
        var notifications = 0
        system.caretJumpSettledObserver = { notifications += 1 }
        let pending = try #require(KeyboardColumnMove(view, documentMove: documentMove))
        if replace {
            let replacement = mounted.document.text + "new document\r\n"
            mounted.document.text = replacement
            system.setText(replacement)
        }
        let caret = NSRange(location: documentMove ? system.text.utf16.count : 130, length: 0)
        view.setSelectedRange(caret)
        if !replace {
            let coordinator = try #require(view.delegate as? EditorView.Coordinator)
            coordinator.userDidScroll(Notification(name: NSScrollView.didLiveScrollNotification, object: scroll))
        }
        let before = scroll.contentView.bounds.origin
        if documentMove {
            pending.revealDocumentEdge(in: view, atEnd: true)
        } else {
            pending.reveal(in: view)
        }
        #expect(notifications == 0)
        #expect(view.selectedRange() == caret)
        #expect(scroll.contentView.bounds.origin == before)
        #expect(mounted.document.text.utf8.elementsEqual(system.text.utf8))
    }
}

extension EditorSourceRevealTests {
    @Test func navigationDuringKeyboardRevealWinsEvenWhenTheOriginStaysAtZero() async throws {
        let line = String(repeating: "abcdefghij", count: 15) + "\n"
        try await withWindow(line: line, controlsBounds: true, repetitions: 24) { system, scroll, _ in
            var config = EditorConfiguration.default
            config.wrapsLines = false
            config.scrollsPastEnd = false
            system.apply(config)
            let view = try #require(system.textView as? EditorTextView)
            try #require(view.window?.makeFirstResponder(view) == true)
            let clip = try #require(scroll.contentView as? ReadingClipView)
            let pending = try #require(KeyboardColumnMove(view))
            view.setSelectedRange(NSRange(location: 130, length: 0))
            var position: NSPoint?
            clip.onConstraint = {
                system.scrollOffset = 0
                position = clip.bounds.origin
            }
            defer { clip.onConstraint = nil }
            pending.reveal(in: view)
            try #require(position == NSPoint.zero)
            #expect(clip.bounds.origin == position)
        }
    }
}
