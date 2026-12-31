import AppKit
@testable import EditorCore
import Testing

extension EditorMultiSelectionTests {
    enum ReplaySelection: CaseIterable {
        case firstOverscroll, original, selectAgain, moveToEnd, moveToStart, navigateDuringEdit
    }

    @Test("Redo after typing over a large paste reveals the original insertion", arguments: ReplaySelection.allCases)
    func pasteHistoryRevealsClosingLine(_ replay: ReplaySelection) async throws {
        let before = "# Desk test\r\n\r\nCafé cafe\u{301} — 你好 👨‍🚀\r\n\r\n~~~swift\r\nlet value = \"λ\"\r\n~~~\r\n"
        let text = pasteSource(repetitions: 1152)
        let original = NSRange(location: 0, length: before.utf16.count)
        let native = NSApplication.shared.isActive ? original : try inactiveUndoSelection(before, paste: text)
        let mounted = mountHistoryWindow(before, replay: replay)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let view = system.textView
        try #require(mounted.window.makeFirstResponder(view))
        let manager = system.undoManager
        manager.groupsByEvent = false
        defer { manager.groupsByEvent = true }
        func check(_ expected: String, _ operation: String) async throws {
            let range = NSRange(location: expected.utf16.count, length: 0)
            if operation == "Paste" || operation.hasPrefix("Redo paste") {
                try requireVisible(range, in: system, stage: "Immediately after \(operation)")
            }
            await system.frameSyncTask?.value
            view.layoutSubtreeIfNeeded()
            try #require(system.text.utf8.elementsEqual(expected.utf8))
            try #require(mounted.document.text.utf8.elementsEqual(expected.utf8))
            try requireVisible(range, in: system, stage: "Settled \(operation)")
        }
        view.selectAll(nil)
        try #require(system.selectedRange == original)
        manager.beginUndoGrouping()
        paste(text, into: view)
        manager.endUndoGrouping()
        try await check(text, "Paste")
        manager.beginUndoGrouping()
        view.insertText("z", replacementRange: NSRange(location: NSNotFound, length: 0))
        manager.endUndoGrouping()
        try await check(text + "z", "Typing")
        manager.undo()
        try await check(text, "Undo typing")
        manager.undo()
        await system.frameSyncTask?.value
        try #require(system.text.utf8.elementsEqual(before.utf8))
        try #require(mounted.document.text.utf8.elementsEqual(before.utf8))
        let expected = (NSApp.isActive || mounted.window.isKeyWindow) ? original : native
        try #require(system.selectedRange == expected)
        let restored = selectBeforeRedo(replay, system, original)
        if replay == .navigateDuringEdit {
            try await verifyNavigationDuringRedo(in: mounted, system: system, expected: text)
            return
        }
        manager.redo()
        try await check(text, "Redo paste after \(restored)")
        manager.redo()
        try await check(text + "z", "Redo typing")
    }

    private func selectBeforeRedo(_ replay: ReplaySelection, _ system: EditorTextSystem,
                                  _ original: NSRange) -> NSRange {
        switch replay {
        case .selectAgain: system.selectedRange = original
        case .moveToEnd: system.selectedRange = NSRange(location: NSMaxRange(original), length: 0)
        case .moveToStart: system.selectedRange = NSRange(location: 0, length: 0)
        case .firstOverscroll, .original, .navigateDuringEdit: break
        }
        return system.selectedRange
    }

    /// In the inactive package helper, AppKit can leave a caret at the end of restored text.
    private func inactiveUndoSelection(_ source: String, paste text: String) throws -> NSRange {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 406, height: 541),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        defer { window.close() }
        let view = NSTextView(usingTextLayoutManager: true)
        view.isRichText = false
        view.allowsUndo = true
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        try #require(window.makeFirstResponder(view))
        view.string = source
        let manager = try #require(view.undoManager)
        manager.groupsByEvent = false
        let full = NSRange(location: 0, length: source.utf16.count)
        view.selectAll(nil)
        try #require(view.selectedRange() == full)
        manager.beginUndoGrouping()
        paste(text, into: view)
        manager.endUndoGrouping()
        try #require(view.string.utf8.elementsEqual(text.utf8))
        manager.beginUndoGrouping()
        view.insertText("z", replacementRange: NSRange(location: NSNotFound, length: 0))
        manager.endUndoGrouping()
        try #require(view.string.utf8.elementsEqual((text + "z").utf8))
        manager.undo()
        try #require(view.string.utf8.elementsEqual(text.utf8))
        manager.undo()
        try #require(view.string.utf8.elementsEqual(source.utf8))
        let restored = view.selectedRange()
        try #require(restored == full || restored == NSRange(location: NSMaxRange(full), length: 0))
        return restored
    }

    func mountHistoryWindow(_ before: String, replay: ReplaySelection) -> EditorViewRealMountSupport.Mounted {
        var configuration = EditorConfiguration.default
        configuration.scrollsPastEnd = replay == .firstOverscroll
        return EditorViewRealMountSupport.mount(
            initialText: before,
            contentRect: NSRect(x: 0, y: 0, width: 406, height: 541), configuration: configuration
        )
    }

    func requireVisible(_ range: NSRange, in system: EditorTextSystem, stage: String) throws {
        let scroll = try #require(system.scrollView)
        try #require(system.selectedRange == range)
        let caret = try #require(system.insertionRect(range, in: scroll))
        let visible = scroll.contentView.bounds
        #expect(caret.height > 0 && caret.minY >= visible.minY && caret.maxY <= visible.maxY,
                "\(stage) insertion \(caret), clip \(visible), inset \(system.textView.textContainerInset)")
    }

    private func verifyNavigationDuringRedo(
        in mounted: EditorViewRealMountSupport.Mounted, system: EditorTextSystem, expected text: String
    ) async throws {
        let manager = system.undoManager
        let scroll = try #require(system.scrollView)
        let relay = RedoNavigation()
        system.textChangeObserver = { _ in
            guard manager.isRedoing, !relay.ran else { return }
            relay.ran = true
            system.scrollToVisible(utf16Range: NSRange(location: 0, length: 0))
        }
        defer { system.textChangeObserver = nil }
        manager.redo()
        await system.frameSyncTask?.value
        try #require(relay.ran)
        #expect(system.text.utf8.elementsEqual(text.utf8))
        #expect(mounted.document.text.utf8.elementsEqual(text.utf8))
        #expect(system.selectedRange == NSRange(location: text.utf16.count, length: 0))
        #expect(system.topVisibleUTF16Offset == 0)
        #expect(scroll.contentView.bounds.minY <= 1)
    }

    @MainActor
    private final class RedoNavigation {
        var ran = false
    }
}

extension EditorMultiSelectionTests {
    @Test("A status row that appears during a redraw keeps the visible end on screen", arguments: [false, true])
    func resizeAtRedrawEnd(holdRedraw: Bool) async throws {
        let source = pasteSource(repetitions: 1152)
        let mounted = mountHistoryWindow(source, replay: .original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let scroll = try #require(system.scrollView as? EditorAttachmentScrollView)
        try #require(mounted.window.makeFirstResponder(system.textView))
        let end = NSRange(location: source.utf16.count, length: 0)
        await system.frameSyncTask?.value
        system.revealSelection(utf16Range: end, flash: false)
        let before = scroll.contentView.bounds
        let first = try #require(system.insertionRect(end, in: scroll))
        try #require(first.minY > before.maxY - 44 && first.maxY <= before.maxY)
        let range = try #require(system.visibleUTF16Range)
        var anchor: EditorRedrawAnchor?
        if holdRedraw {
            anchor = system.visibleInsertion(after: end, in: range)
            try #require(anchor != nil)
        }
        let old = scroll.frame.size
        scroll.setFrameSize(NSSize(width: old.width, height: old.height - 34))
        if let anchor {
            #expect(system.redrawAnchor == nil)
            system.restoreDisplacedInsertion(anchor) { true }
        }
        let after = scroll.contentView.bounds
        try #require(after.height < before.height && after.width == before.width)
        #expect(system.selectedRange == end)
        let rect = try #require(system.insertionRect(end, in: scroll))
        #expect(
            rect.minY >= after.minY && rect.maxY <= after.maxY,
            "Caret \(rect) after resizing from \(before) to \(after)"
        )
    }
}

extension EditorSourceRevealTests {
    @Test("A second scroll interrupts capture on an individually measured last row")
    func reentrantMeasuredInsertion() async throws {
        try await withWindow(repetitions: 890) { system, scroll, _ in
            let view = system.textView
            try #require(view.window?.makeFirstResponder(view) == true)
            system.setText(String(view.string.dropLast()))
            let end = system.lineIndex.utf16Length
            try #require(end > 1 && end < ContentHeightMeter.estimationThreshold)
            let insertion = NSRange(location: end, length: 0)
            system.revealSelection(utf16Range: insertion, flash: false)
            let range = try #require(system.visibleUTF16Range)
            let edit = NSRange(location: end - 1, length: 1)
            let anchor = try #require(system.visibleInsertion(after: edit, in: range))
            scroll.onNextRead = { system.cancelPendingExternalViewport() }
            withExtendedLifetime(anchor) {
                #expect(system.activeRedrawHeight == 0)
                #expect(system.redrawAnchor == nil)
            }
            #expect(scroll.onNextRead == nil)
            scroll.onNextRead = { system.cancelPendingExternalViewport() }
            #expect(system.visibleInsertion(after: edit, in: range) == nil)
            #expect(scroll.onNextRead == nil)
        }
    }
}

extension EditorMultiSelectionTests {
    enum EndPlacement: CaseIterable { case original, statusFirst, corrected, taller, moved, scrolled }

    @Test("A transient height loss after Redo does not hide the last insertion", arguments: EndPlacement.allCases)
    func redoBeforeFinalLayout(_ placement: EndPlacement) async throws {
        let before = "# Desk test\r\n\r\nCafé cafe\u{301} — 你好 👨‍🚀\r\n\r\n~~~swift\r\nlet value = \"λ\"\r\n~~~\r\n"
        let mounted = mountHistoryWindow(before, replay: .original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let text = pasteSource(repetitions: 1152)
        let end = NSRange(location: text.utf16.count, length: 0)
        let scroll = try #require(system.scrollView as? EditorAttachmentScrollView)
        let view = system.textView
        let manager = system.undoManager
        try #require(mounted.window.makeFirstResponder(view))
        manager.groupsByEvent = false
        defer { manager.groupsByEvent = true }
        view.selectAll(nil)
        manager.beginUndoGrouping()
        paste(text, into: view)
        manager.endUndoGrouping()
        await system.frameSyncTask?.value
        manager.undo()
        await system.frameSyncTask?.value
        try #require(system.text.utf8.elementsEqual(before.utf8))
        manager.redo()
        try requireVisible(end, in: system, stage: "Redo before layout")
        if placement == .corrected {
            try recoverPartiallyClipped(end, in: system, scroll: scroll)
        }
        if placement == .moved {
            system.scrollToVisible(utf16Range: NSRange(location: 0, length: 0))
            try #require(system.topVisibleUTF16Offset == 0)
        }
        mounted.window.displayIfNeeded()
        system.layoutManager.textViewportLayoutController.layoutViewport()
        try contractLastParagraph(in: system, scroll: scroll, text: text, placement: placement)
        if placement == .scrolled {
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 0))
            scroll.reflectScrolledClipView(clip)
            try #require(system.topVisibleUTF16Offset == 0)
        }
        await system.frameSyncTask?.value
        view.layoutSubtreeIfNeeded()
        mounted.window.displayIfNeeded()
        #expect(system.text.utf8.elementsEqual(text.utf8))
        #expect(system.selectedRange == end)
        if placement == .moved || placement == .scrolled {
            #expect(system.topVisibleUTF16Offset == 0)
        } else {
            try requireVisible(end, in: system, stage: "After layout and status bar")
        }
    }

    private func recoverPartiallyClipped(_ end: NSRange, in system: EditorTextSystem, scroll: NSScrollView) throws {
        let rect = try #require(system.insertionRect(end, in: scroll))
        system.scrollOffset = rect.maxY - scroll.contentView.bounds.height - 4
        try #require(scroll.contentView.bounds.maxY < rect.maxY)
        let owner = try #require(system.beginSourceReveal(at: end.location, restoring: system.selectionSet))
        system.settleImmediateInsertion(end, during: owner)
        system.finishSourceReveal(owner)
        try requireVisible(end, in: system, stage: "Synchronous correction")
    }

    private func contractLastParagraph(
        in system: EditorTextSystem,
        scroll: NSScrollView,
        text: String,
        placement: EndPlacement
    ) throws {
        // Model two rows of temporary shrink while the final fragment is
        // invalid, followed by a status row. AppKit performs the clamp.
        let view = system.textView
        let storage = try #require(view.textStorage)
        let tail = (text as NSString).range(of: "Tail marker")
        let old = view.frame.size
        let size = scroll.frame.size
        let shorter = NSSize(width: size.width, height: size.height - 17)
        if placement == .statusFirst {
            scroll.setFrameSize(shorter)
        } else if placement == .taller || placement == .scrolled {
            scroll.setFrameSize(NSSize(width: size.width, height: size.height + 17))
        }
        storage.edited(.editedAttributes, range: tail, changeInLength: 0)
        view.setFrameSize(.init(width: old.width, height: old.height - 38.5))
        view.setFrameSize(old)
        if placement != .statusFirst {
            scroll.setFrameSize(placement == .taller || placement == .scrolled ? size : shorter)
        }
    }
}

extension EditorMultiSelectionTests {
    enum RevealTiming: CaseIterable {
        case beforeHeightPass, afterHeightPass, newerJump, scrolledAway, changedLayout, shortened, lostFocus
    }

    @Test("The final styled row survives an ordinary jump without a trailing newline",
          arguments: RevealTiming.allCases, [false, true])
    func finalRowAfterJump(_ timing: RevealTiming, keyboard: Bool) async throws {
        let text = String(pasteSource(repetitions: 1152).dropLast())
        try #require(text.hasSuffix("Tail marker ✓"))
        let end = NSRange(location: text.utf16.count, length: 0)
        let mounted = mountHistoryWindow(text, replay: .original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let view = system.textView
        let scroll = try #require(system.scrollView)
        let storage = try #require(view.textStorage)
        try #require(mounted.window.makeFirstResponder(view))
        await system.frameSyncTask?.value
        try EditorViewRealMountSupport.goToEnd(end, in: system, keyboard: keyboard)
        if timing != .beforeHeightPass {
            await system.frameSyncTask?.value
        }
        let clip = scroll.contentView
        let rect = try #require(system.insertionRect(end, in: scroll))
        let full = view.frame.size
        try #require(rect.height > 0 && rect.minY >= clip.bounds.minY && rect.maxY <= clip.bounds.maxY)
        if try await supersedeJump(timing, system: system, scroll: scroll) {
            return
        }
        // Let AppKit constrain the clip to the start of the last row
        // plus the inset while the final paragraph is being restyled.
        let smaller = ceil(rect.minY + view.textContainerInset.height)
        try #require(smaller < rect.maxY && smaller < full.height)
        storage.edited(.editedAttributes, range: (text as NSString).range(of: "Tail marker"), changeInLength: 0)
        view.setFrameSize(NSSize(width: full.width, height: smaller))
        let contracted = clip.bounds
        if timing != .beforeHeightPass && timing != .afterHeightPass {
            #expect(view.frame.height <= smaller + 0.5)
        }
        if timing == .changedLayout || timing == .lostFocus {
            return
        }
        view.setFrameSize(full)
        await system.frameSyncTask?.value
        view.layoutSubtreeIfNeeded()
        mounted.window.displayIfNeeded()
        #expect(system.text.utf8.elementsEqual(text.utf8))
        #expect(system.selectedRange == end)
        if timing == .newerJump || timing == .scrolledAway {
            #expect(system.topVisibleUTF16Offset == 0)
        } else {
            try requireVisible(end, in: system, stage: "After final row contraction to \(contracted)")
        }
    }

    private func supersedeJump(
        _ timing: RevealTiming, system: EditorTextSystem, scroll: NSScrollView
    ) async throws -> Bool {
        let clip = scroll.contentView
        let view = system.textView
        if timing == .scrolledAway {
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 0))
            scroll.reflectScrolledClipView(clip)
        } else if timing == .newerJump {
            system.scrollToVisible(utf16Range: NSRange(location: 0, length: 0))
        }
        if timing == .shortened {
            system.setText("Short")
            await system.frameSyncTask?.value
            system.syncFrameHeightToContent()
            #expect(view.frame.height < 2 * clip.bounds.height)
            #expect(system.text == "Short")
            return true
        } else if timing == .changedLayout {
            var revised = EditorConfiguration.default
            revised.scrollsPastEnd = false
            revised.lineHeightMultiple += 0.1
            system.apply(revised)
        } else if timing == .lostFocus {
            try #require(view.window?.makeFirstResponder(nil) == true)
        }
        return false
    }
}
