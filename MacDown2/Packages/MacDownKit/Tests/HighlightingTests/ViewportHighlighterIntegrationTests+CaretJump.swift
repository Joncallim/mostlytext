import AppKit
@testable import EditorCore
@testable import Highlighting
import Testing
import Themes

extension ViewportHighlighterIntegrationTests {
    @Test(.timeLimit(.minutes(2)))
    func settledJumpRepaintsWithoutALastBoundsNotification() async throws {
        let prefix = "## Origin\n\n" + String(repeating: "plain words\n\n", count: 120)
        let padding = String(repeating: "0123456789", count: 10) + "\n"
        let source = prefix + "## Destination\n\n```\n" + String(repeating: padding, count: 10000) + "```\n"
        try await withPaintedOrigin(source) { system, highlighter, headingColour in
            let scroll = try #require(system.textView.enclosingScrollView)
            let session = try #require(highlighter.viewportSession)
            let storage = try #require(system.textView.textStorage)
            let readback = PresentationNotificationReadback()
            let observer = readback.observe(storage)
            defer { NotificationCenter.default.removeObserver(observer) }
            let target = prefix.utf16.count + 3
            try #require(foreground(in: system, at: target) == nil)
            let caret = NSRange(location: prefix.utf16.count - 1, length: 0)
            // Model the last reflow finishing without another clip bounds change.
            // No edit, manual paint or user scroll may be needed for the heading.
            scroll.contentView.postsBoundsChangedNotifications = false
            let visible = try await checkJump(in: system, to: caret, headingAt: target, colour: headingColour)
            let top = NSRange(location: 0, length: 0)
            let returned = try await checkJump(in: system, to: top, headingAt: 3, colour: headingColour)
            // Correct attributes alone can leave TextKit drawing cached plain glyphs.
            #expect(readback.ranges == [visible, returned])
            #expect(system.textView.string == source)
            #expect(session.fullParseCount == 1)
        }
    }

    enum CapEdit: CaseIterable {
        case typing, switchToPlain, composition, replaceComposition, closeDuringComposition

        var marksText: Bool {
            self == .composition || self == .replaceComposition || self == .closeDuringComposition
        }

        @MainActor
        func finish(in view: NSTextView) {
            if self == .replaceComposition {
                view.insertText("日", replacementRange: NSRange(location: NSNotFound, length: 0))
            } else {
                view.unmarkText()
            }
        }
    }

    @Test(.timeLimit(.minutes(2)), arguments: CapEdit.allCases)
    func crossingTheLimitRedrawsAlreadyVisibleParagraphs(_ edit: CapEdit) async throws {
        let prefix = "## Alpha 🦋\r\n\r\nA **different** paragraph.\r\n\r\n```\n"
        let line = String(repeating: "x", count: 99) + "\n"
        let room = NeonSyntaxHighlighter.viewportMaxUTF16Units - prefix.utf16.count
        let source = prefix + String(repeating: line, count: room / 100) + String(repeating: "x", count: room % 100)
        try await withPaintedOrigin(source) { system, highlighter, _ in
            let storage = try #require(system.textView.textStorage)
            let original = (source as NSString).range(of: "different")
            let colour = try await waitForForeground(in: system, at: original.location)
            try #require(colour != nil)
            let readback = PresentationNotificationReadback()
            let observer = readback.observe(storage)
            defer { NotificationCenter.default.removeObserver(observer) }
            let before = highlighter.presentationClearCount
            let insertion = NSRange(location: 4, length: 0)
            system.textView.setSelectedRange(insertion)
            let character = edit.marksText ? "に" : "x"
            if edit.marksText {
                system.textView.setMarkedText(character, selectedRange: NSRange(location: 1, length: 0),
                                              replacementRange: insertion)
                try #require(system.textView.hasMarkedText())
            } else {
                system.textView.insertText(character, replacementRange: insertion)
                if edit == .switchToPlain {
                    highlighter.setLanguage(nil)
                }
            }
            let notifications = readback.ranges.count
            try await waitForViewportWork(while: highlighter.presentationClearCount == before)
            try #require(highlighter.presentationClearCount == before + 1)
            let moved = NSRange(location: original.location + 1, length: original.length)
            #expect(highlighter.state.isReduced == (edit != .switchToPlain))
            if edit.marksText {
                try #require(system.textView.hasMarkedText())
                #expect(readback.ranges.count == notifications)
                if edit == .closeDuringComposition {
                    await verifyCloseBeforeUnmark(system, highlighter)
                    return
                }
                edit.finish(in: system.textView)
                try await waitForViewportWork(while: readback.ranges.count == notifications)
                #expect(!system.textView.hasMarkedText())
            }
            #expect(foreground(in: system, at: moved.location) == nil)
            // The editor can still display a cached, coloured line after its
            // rendering attributes are gone. The newly plain paragraph must
            // be redrawn before the user moves the viewport.
            #expect(readback.ranges.contains { NSIntersectionRange($0, moved) == moved })
            #expect(readback.ranges.allSatisfy { $0.length <= MarkdownSectionCache.windowLimit })
            let committed = edit == .replaceComposition ? "日" : character
            #expect(storage.string == (source as NSString).replacingCharacters(in: insertion, with: committed))
            #expect(system.selectedRange == NSRange(location: 5, length: 0))
        }
    }

    private func verifyCloseBeforeUnmark(_ system: EditorTextSystem, _ highlighter: NeonSyntaxHighlighter) async {
        highlighter.tearDown()
        let retired = highlighter.presentationClearCount
        system.textView.unmarkText()
        await withCheckedContinuation { done in
            DispatchQueue.main.async { done.resume() }
        }
        #expect(highlighter.presentationClearCount == retired)
    }

    @Test("Both headings stay coloured across a late layout of the jump destination",
          .timeLimit(.minutes(2)), arguments: [false, true])
    func jumpAcrossHeadingEdge(readPrevious: Bool) async throws {
        let prefix = "## Origin\n\n" + String(repeating: "plain words\n\n", count: 119)
        let destination = prefix + "## Landmark\n\n"
        let padding = String(repeating: "0123456789", count: 10) + "\n"
        let source = destination + "## Destination\n\n```\n" + String(repeating: padding, count: 10000) + "```\n"
        try await withPaintedOrigin(source) { system, highlighter, headingColour in
            let scroll = try #require(system.textView.enclosingScrollView)
            let session = try #require(highlighter.viewportSession)
            let storage = try #require(system.textView.textStorage)
            let readback = PresentationNotificationReadback()
            let observer = readback.observe(storage)
            defer { NotificationCenter.default.removeObserver(observer) }
            scroll.contentView.postsBoundsChangedNotifications = false
            let edge = prefix.utf16.count
            let target = destination.utf16.count + 3
            let caret = NSRange(location: destination.utf16.count - 1, length: 0)
            try #require(foreground(in: system, at: edge + 3) == nil)
            let settled = try #require(system.caretJumpSettledObserver)
            defer { system.caretJumpSettledObserver = settled }
            var inspected = false
            if readPrevious {
                // The preceding blank paragraph may already have a measured
                // height when TextKit receives the final redraw.
                system.caretJumpSettledObserver = { [weak system] in
                    inspected = system?.layoutFragmentFrame(atUTF16Location: edge - 1) != nil
                    settled()
                }
            }
            let visible = try await checkJump(in: system, to: caret, headingAt: target, colour: headingColour)
            system.caretJumpSettledObserver = settled
            #expect(inspected == readPrevious)
            let clip = scroll.contentView.bounds
            system.layoutManager.textViewportLayoutController.layoutViewport()
            let final = try #require(system.visibleUTF16Range)
            try #require(NSLocationInRange(edge + 3, final))
            try #require(NSLocationInRange(target, final))
            #expect(scroll.contentView.bounds == clip)
            #expect(foreground(in: system, at: edge + 3) == headingColour)
            #expect(foreground(in: system, at: target) == headingColour)
            #expect(system.selectedRange == caret)
            #expect(visible == final)
            let top = NSRange(location: 0, length: 0)
            let returned = try await checkJump(in: system, to: top, headingAt: 3, colour: headingColour)
            #expect(readback.ranges == [final, returned])
            #expect(system.textView.string == source)
            #expect(session.fullParseCount == 1)
        }
    }

    @Test("A queued final jump retires with the Markdown highlighter", arguments: [false, true])
    func retireQueuedJump(closing: Bool) async throws {
        let source = "## Origin\n\n```\n" + String(repeating: "plain words\n", count: 85000) + "```\n"
        try await withPaintedOrigin(source) { system, highlighter, _ in
            let painter = try #require(highlighter.viewportPainter)
            let count = painter.validationPassCount
            let caret = system.selectedRange
            let notify = try #require(system.caretJumpSettledObserver)
            notify()
            try #require(painter.refreshScheduled)
            if closing {
                highlighter.tearDown()
            } else {
                highlighter.setLanguage(nil)
            }
            notify()
            await withCheckedContinuation { done in
                DispatchQueue.main.async { done.resume() }
            }
            #expect(system.caretJumpSettledObserver == nil)
            #expect(highlighter.viewportPainter == nil)
            #expect(painter.validationPassCount == count)
            #expect(system.textView.string == source)
            #expect(system.selectedRange == caret)
        }
    }

    @Test("Command arrows redraw a wrapped document even if the final clip change is silent",
          .timeLimit(.minutes(2)), arguments: [false, true])
    func nativeDocumentEnds(trailingBreak: Bool) async throws {
        let row = "A **bold** span, a value of `ten`, and a note in multiple scripts. こんにちは 🌕 café e\u{301}.\r\n\r\n"
        let source = "# After changes\r\n\r\n" + String(repeating: row, count: 1600)
            + "## End of test\r\n\r\nTail marker ✓" + (trailingBreak ? "\r\n" : "")
        let tail = (source as NSString).range(of: "End of test")
        try await withPaintedOrigin(source) { system, _, headingColour in
            let view = system.textView
            let window = try #require(view.window)
            let scroll = try #require(view.enclosingScrollView)
            try #require(window.makeFirstResponder(view))
            scroll.contentView.postsBoundsChangedNotifications = false
            for toStart in [false, true] {
                let symbol = toStart ? "\u{f700}" : "\u{f701}"
                let event = try #require(NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [.command, .function, .numericPad],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    characters: symbol, charactersIgnoringModifiers: symbol,
                    isARepeat: false, keyCode: toStart ? 126 : 125
                ))
                view.keyDown(with: event)
                let insertion = NSRange(location: toStart ? 0 : source.utf16.count, length: 0)
                try #require(view.selectedRange() == insertion)
                let colour = try await waitForForeground(in: system, at: toStart ? 3 : tail.location)
                #expect(colour == headingColour)
                let caret = try #require(system.insertionRect(insertion, in: scroll))
                #expect(caret.height > 0)
                let bounds = scroll.contentView.bounds
                #expect(caret.minY >= bounds.minY && caret.maxY <= bounds.maxY)
                #expect(view.selectedRange() == insertion)
                #expect(view.string.utf8.elementsEqual(source.utf8))
            }
        }
    }

    private func withPaintedOrigin(
        _ source: String, perform: (EditorTextSystem, NeonSyntaxHighlighter, NSColor) async throws -> Void
    ) async throws {
        let identity = UUID().uuidString
        var configuration = EditorConfiguration.default
        configuration.scrollsPastEnd = false
        let system = EditorTextSystem(identity: identity, initialText: source, configuration: configuration)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 750, height: 450))
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = scroll
        scroll.documentView = system.textView
        system.scrollView = scroll
        system.textView.frame.size.width = scroll.bounds.width
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        let syntaxStore = SyntaxHighlightStore()
        defer { syntaxStore.evictAll(); window.close() }
        let highlighter = try #require(syntaxStore.highlighter(
            for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
        ) as? NeonSyntaxHighlighter)
        let session = try #require(highlighter.viewportSession)
        await session.waitForPendingParse()
        let originColour = try await waitForForeground(in: system, at: 3)
        let headingColour = try #require(originColour)
        // The initial heading can have colour before the publication's
        // deferred coverage check runs. With Reduce Motion that check can
        // see the first jump immediately. Isolate the two settled redraws.
        let painter = try #require(highlighter.viewportPainter)
        let deadline = ContinuousClock.now + .seconds(1)
        while painter.hasPendingCoverageCheck || painter.refreshScheduled {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(1))
        }
        try await perform(system, highlighter, headingColour)
    }

    private func checkJump(in system: EditorTextSystem, to caret: NSRange,
                           headingAt offset: Int, colour: NSColor) async throws -> NSRange {
        await withCheckedContinuation { continuation in
            system.revealSelection(utf16Range: caret, flash: false, animated: true) { continuation.resume() }
        }
        let visible = try #require(system.visibleUTF16Range)
        try #require(NSLocationInRange(offset, visible))
        let destinationColour = try await waitForForeground(in: system, at: offset)
        #expect(destinationColour == colour)
        #expect(system.selectedRange == caret)
        return visible
    }

    private func waitForForeground(in system: EditorTextSystem, at offset: Int) async throws -> NSColor? {
        let deadline = ContinuousClock.now + .seconds(1)
        while ContinuousClock.now < deadline {
            if let colour = foreground(in: system, at: offset) {
                return colour
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        return foreground(in: system, at: offset)
    }

    private func foreground(in system: EditorTextSystem, at offset: Int) -> NSColor? {
        let content = system.contentStorage
        let origin = content.documentRange.location
        guard let start = content.location(origin, offsetBy: offset) else { return nil }
        var result: NSColor?
        system.layoutManager.enumerateRenderingAttributes(from: start, reverse: false) { _, attributes, range in
            if content.offset(from: origin, to: range.location) <= offset,
               offset < content.offset(from: origin, to: range.endLocation) {
                result = attributes[.foregroundColor] as? NSColor
            }
            return false
        }
        return result
    }
}
