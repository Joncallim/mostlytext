import AppKit
@testable import EditorCore
import Testing

extension EditorSourceRevealTests {
    @Test("An immediate jump reveals the full insertion even at a fractional clip edge",
          arguments: [0.0, 0.5])
    func firstInsertionAtClipEdge(overlap: CGFloat) async throws {
        try await withWindow(line: "row\n") { system, scroll, _ in
            let view = system.textView
            let source = view.string
            let target = NSRange(location: 40, length: 0)
            let clip = scroll.contentView
            let line = try #require(system.insertionRect(target, in: scroll))
            system.scrollOffset = line.minY + overlap
            let before = clip.bounds
            let initial = try #require(system.insertionRect(target, in: scroll))
            try #require(before.minY == initial.minY + overlap)
            var completions = 0
            system.revealSelection(utf16Range: target, flash: false) { completions += 1 }
            let visible = try #require(system.visibleUTF16Range)
            let caret = try #require(system.insertionRect(target, in: scroll))
            let after = clip.bounds
            #expect(NSLocationInRange(target.location, visible))
            #expect(caret.minY >= after.minY)
            #expect(caret.maxY <= after.maxY)
            #expect(after.minX == before.minX)
            #expect(before.minY - after.minY <= overlap)
            if overlap == 0 {
                #expect(before == after)
            }
            #expect(system.selectedRange == target)
            #expect(completions == 1)
            #expect(system.sourceReveal == nil)
            #expect(view.string == source)
        }
    }

    @Test("A newer scroll wins while the proposed insertion position is being constrained")
    func interruptInsertionAtConstraint() async throws {
        try await withWindow(line: "row\n", controlsBounds: true) { system, scroll, _ in
            let target = NSRange(location: 40, length: 0)
            system.selectedRange = target
            let clip = try #require(scroll.contentView as? ReadingClipView)
            let caret = try #require(system.insertionRect(target, in: scroll))
            system.scrollOffset = caret.minY + 0.5
            let reveal = try #require(system.beginSourceReveal(at: target.location))
            var interrupted = false
            clip.onConstraint = {
                interrupted = true
                system.scrollOffset = 0
            }
            defer { clip.onConstraint = nil }
            system.settleImmediateInsertion(target, during: reveal)
            try #require(interrupted)
            #expect(system.selectedRange == target)
            #expect(system.sourceReveal == nil)
            #expect(clip.bounds.minY == 0)
        }
    }

    @Test("A rewrap during the last clip check invalidates the earlier caret measurement",
          arguments: [false, true])
    func rewrapWhileCheckingInsertion(late: Bool) async throws {
        let line = String(repeating: "word ", count: 9) + "\n"
        try await withWindow(line: line, controlsBounds: true) { system, scroll, _ in
            let container = try #require(system.textView.textContainer)
            container.widthTracksTextView = false
            let target = NSRange(location: 4 * line.utf16.count, length: 0)
            system.selectedRange = target
            let clip = try #require(scroll.contentView as? ReadingClipView)
            let lineRect = try #require(system.insertionRect(target, in: scroll))
            system.scrollOffset = lineRect.minY + 0.5
            let reveal = try #require(system.beginSourceReveal(at: target.location))
            defer { system.finishSourceReveal(reveal) }
            var afterRewrap: NSPoint?
            let rewrap: @MainActor () -> Void = {
                container.size.width = 100
                afterRewrap = clip.bounds.origin
            }
            if late {
                clip.onConstraint = { scroll.onNextRead = rewrap }
            } else {
                clip.onRead = rewrap
            }
            defer { clip.onRead = nil; clip.onConstraint = nil; scroll.onNextRead = nil }
            system.settleImmediateInsertion(target, during: reveal)
            let retained = try #require(afterRewrap)
            let result = clip.bounds.origin
            let updated = try #require(system.insertionRect(target, in: scroll))
            try #require(updated.minY > lineRect.maxY)
            #expect(result == retained)
            #expect(system.selectedRange == target)
        }
    }
}

extension EditorSourceRevealTests {
    enum ColumnChange: CaseIterable {
        case vertical, horizontal, navigation, lateScroll, duringResize, wheel, selection, paneResize

        var grows: Bool {
            self == .duringResize || self == .wheel
        }

        var offset: CGFloat {
            self == .wheel ? 1.125 : 0
        }

        @MainActor func observe(
            _ view: NSTextView, in scroll: SourceRevealScrollView, clip: ReadingClipView,
            interrupt: @escaping @MainActor () -> Void
        ) -> NSObjectProtocol? {
            if grows {
                view.postsFrameChangedNotifications = true
                return NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification, object: view, queue: nil
                ) { _ in MainActor.assumeIsolated { interrupt() } }
            }
            if self == .lateScroll {
                clip.onConstraint = { scroll.onNextRead = interrupt }
            } else if self == .selection {
                clip.onConstraint = { clip.onRead = interrupt }
            } else {
                clip.onConstraint = interrupt
            }
            return nil
        }

        @MainActor func interrupt(_ system: EditorTextSystem, in clip: NSClipView) {
            switch self {
            case .vertical, .lateScroll, .duringResize:
                clip.scroll(to: NSPoint(x: 0, y: 0.125))
            case .horizontal:
                clip.scroll(to: NSPoint(x: 0.125, y: 0))
            case .navigation:
                system.scrollOffset = 0
            case .wheel:
                guard let window = clip.window, let scroll = system.scrollView else { return }
                let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
                clip.scroll(to: NSPoint(x: 0, y: offset - 1 / window.backingScaleFactor))
                coordinator.userDidScroll(Notification(name: NSScrollView.didLiveScrollNotification, object: scroll))
            case .paneResize:
                system.scrollView?.bounds.size.width += 1
            case .selection:
                system.textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
        }
    }

    @Test("A row behind a permanent scrollbar cannot move the reader sideways", arguments: [true, false])
    func restoreAboveBottomInset(covered: Bool) async throws {
        let line = String(repeating: "abcdefghij", count: 15) + "\n"
        try await withWindow(line: line, repetitions: 36) { system, scroll, _ in
            var config = EditorConfiguration.default
            config.wrapsLines = false
            config.scrollsPastEnd = false
            system.apply(config)
            scroll.automaticallyAdjustsContentInsets = false
            scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 17, right: 17)
            scroll.layoutSubtreeIfNeeded()
            let clip = scroll.contentView
            let target = NSRange(location: 22 * line.utf16.count + 130, length: 0)
            system.selectedRange = target
            system.textView.frame.size = NSSize(width: 1800, height: 1200)
            clip.scroll(to: .zero)
            let caret = try #require(system.insertionRect(target, in: scroll))
            let offset = caret.midY - clip.bounds.height + (covered ? 8 : 32)
            try #require(offset > 0 && caret.minX > clip.bounds.maxX)
            system.restoreReadingPosition(EditorViewportSnapshot(selectedRange: target, scrollOffset: offset))
            let request = try #require(system.readingRequest)
            try #require(!system.applyPendingExternalViewport())
            system.applyPendingScrollOffset()
            let before = clip.bounds
            try #require(clip.contentInsets.bottom == 17 && before.minX == 0)
            try #require(caret.midY < before.maxY && (caret.midY >= before.maxY - 17) == covered)
            system.finishReadingPosition(request)
            #expect(clip.bounds.minY == before.minY)
            #expect(covered ? clip.bounds.minX == 0 : clip.bounds.minX > 0)
            #expect(system.selectedRange == target && !system.isRestoringReadingPosition)
        }
    }

    @Test("A newer scroll or selection takes priority over a restored column", arguments: ColumnChange.allCases)
    func scrollDuringColumnRestore(_ change: ColumnChange) async throws {
        let line = String(repeating: "abcdefghij", count: 15) + "\n"
        try await withWindow(line: line, controlsBounds: true, repetitions: 24) { system, scroll, _ in
            var config = EditorConfiguration.default
            config.wrapsLines = false
            config.scrollsPastEnd = false
            system.apply(config)
            let clip = try #require(scroll.contentView as? ReadingClipView)
            let target = NSRange(location: 130, length: 0)
            system.selectedRange = target
            system.textView.frame.size = NSSize(width: change.grows ? 800 : 1800, height: 800)
            clip.scroll(to: .zero)
            let caret = try #require(system.insertionRect(target, in: scroll))
            try #require(caret.minX > clip.bounds.maxX && clip.bounds.contains(NSPoint(x: 1, y: caret.midY)))
            system.restoreReadingPosition(EditorViewportSnapshot(selectedRange: target, scrollOffset: change.offset))
            let request = try #require(system.readingRequest)
            try #require(!system.applyPendingExternalViewport())
            system.applyPendingScrollOffset()
            try #require(clip.bounds.minY == change.offset)
            var moved: NSPoint?
            let interrupt: @MainActor () -> Void = {
                guard moved == nil else { return }
                change.interrupt(system, in: clip)
                moved = clip.bounds.origin
            }
            let observer = change.observe(system.textView, in: scroll, clip: clip, interrupt: interrupt)
            defer {
                if let observer {
                    NotificationCenter.default.removeObserver(observer)
                }
                clip.onConstraint = nil
                clip.onRead = nil
                scroll.onNextRead = nil
            }
            system.finishReadingPosition(request)
            let position = try #require(moved)
            let stayed = change == .navigation || change == .selection || change == .paneResize
            try #require(stayed ? position == .zero : position != .zero)
            #expect(clip.bounds.origin == position)
            let expected = change == .selection ? NSRange(location: 0, length: 0) : target
            #expect(system.selectedRange == expected && !system.isRestoringReadingPosition)
        }
    }
}

extension EditorSourceRevealTests {
    @Test("A replacement height pass still owns the last insertion")
    func rescheduleFinalInsertionDuringConstraint() async throws {
        let text = String(repeating: "short line\r\n", count: 400) + "final"
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: text, configuration: .default)
        let scroll = EditorAttachmentScrollView(frame: NSRect(x: 0, y: 0, width: 540, height: 312))
        let clip = ReadingClipView(frame: scroll.bounds)
        scroll.contentView = clip
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = scroll
        defer {
            clip.onConstraint = nil
            window.orderOut(nil)
            window.close()
            system.prepareForDeallocation()
        }
        scroll.documentView = system.textView
        system.scrollView = scroll
        system.textView.frame = scroll.bounds
        window.orderFront(nil)
        try #require(window.makeFirstResponder(system.textView))
        scroll.layoutSubtreeIfNeeded()
        let end = NSRange(location: text.utf16.count, length: 0)
        system.revealSelection(utf16Range: end, flash: false)
        await system.frameSyncTask?.value
        let rect = try #require(system.insertionRect(end, in: scroll))
        try checkReplacement(of: rect, insertion: end, system: system, scroll: scroll, clip: clip)
        // Model the final row moving down after its visible end was saved.
        system.scrollOffset = rect.maxY - clip.bounds.height - 5
        try #require(clip.bounds.maxY < rect.maxY)
        scroll.keepVisibleEnd(end, in: clip.bounds, bottom: clip.bounds.maxY, owner: system)
        let task = Task { @MainActor in
            clip.onConstraint = { system.scheduleFrameHeightSync() }
            scroll.finishInsertionLayout()
        }
        system.frameSyncTask = task
        await task.value
        try #require(clip.onConstraint == nil && task.isCancelled)
        await system.frameSyncTask?.value
        let final = try #require(system.insertionRect(end, in: scroll))
        #expect(final.maxY <= clip.bounds.maxY)
        #expect(system.selectedRange == end && system.text.utf8.elementsEqual(text.utf8))
    }

    private func checkReplacement(
        of rect: NSRect, insertion end: NSRange, system: EditorTextSystem,
        scroll: EditorAttachmentScrollView, clip: ReadingClipView
    ) throws {
        let view = try #require(system.textView as? EditorTextView)
        let bounds = clip.bounds
        @MainActor func measure(_ generation: UInt64) {
            let context = EditorAttachmentScrollView.RevealContext(clip: clip, generation: generation)
            scroll.keepRevealedEnd(end, rect: rect, in: bounds, owner: system, context: context)
        }
        @MainActor func minimum() -> CGFloat {
            scroll.minimumRevealedEnd(for: view, owner: system, height: rect.midY)
        }
        let before = scroll.rowGeneration
        measure(before)
        try #require(minimum() > 0)
        clip.onRead = { system.invalidateRevealedEnd() }
        #expect(minimum() == 0)
        #expect(clip.onRead == nil)
        measure(before)
        #expect(minimum() == 0)
        measure(scroll.rowGeneration)
        clip.onRead = { measure(scroll.rowGeneration) }
        #expect(minimum() == 0)
        #expect(minimum() > 0)
        let full = view.frame.size
        try #require(bounds.maxY >= rect.maxY && full.height >= rect.maxY)
        let partial = NSSize(width: full.width, height: rect.midY)
        clip.onRead = { measure(scroll.rowGeneration) }
        view.setFrameSize(partial)
        #expect(clip.onRead == nil)
        #expect(view.frame.height >= rect.maxY && clip.bounds.maxY >= rect.maxY)
        view.setFrameSize(full)
        measure(scroll.rowGeneration)
        let wider = NSSize(width: full.width + 10, height: full.height)
        clip.onRead = { view.setFrameSize(wider) }
        view.setFrameSize(partial)
        #expect(clip.onRead == nil)
        #expect(view.frame.size == wider)
        view.setFrameSize(full)
        system.invalidateRevealedEnd()
    }
}

extension EditorSourceRevealTests {
    @Test("The visible tail stays inside both highlight queries when the editor scrolls past the end")
    func visibleTailWithAnInset() async throws {
        try await withWindow { system, scroll, tail in
            system.apply(.default)
            let view = system.textView
            try #require(view.textContainerOrigin.y >= scroll.contentView.bounds.height)
            system.scrollToVisible(utf16Range: tail)
            scroll.layoutSubtreeIfNeeded()
            let anchor = NSRange(location: tail.location, length: 0)
            let caret = try #require(system.insertionRect(anchor, in: scroll))
            let clip = scroll.contentView.bounds
            try #require(caret.minY >= clip.minY && caret.maxY <= clip.maxY)
            let measured = system.highlightViewport(limit: 65536)
            let visible = try #require(system.visibleUTF16Range)
            #expect(NSIntersectionRange(visible, tail) == tail)
            #expect(measured == visible)
            #expect(system.highlightViewport(limit: visible.length - 1) == nil)
        }
    }
}

extension EditorSourceRevealTests {
    @Test("A paragraph lookup cannot return the old window after it loses the editor")
    func highlightRequiresTheMeasuredOwner() async throws {
        try await withWindow(line: "row\n", controlsBounds: true, repetitions: 400) { system, scroll, _ in
            let clip = try #require(scroll.contentView as? ReadingClipView)
            try #require(system.highlightViewport(limit: 65536) != nil)
            clip.onRead = { system.scrollView = nil }
            defer { clip.onRead = nil }
            let result = system.highlightViewport(limit: 65536)
            #expect(clip.onRead == nil)
            #expect(system.scrollView == nil)
            #expect(result == nil)
        }
    }
}

extension EditorMultiSelectionTests {
    @Test("Redo reveals the insertion before the untouched suffix even after a move")
    func redoBeforeSuffix() async throws {
        let suffix = String(repeating: "untouched 🐝\r\n", count: 120)
        let text = pasteSource(repetitions: 1152)
        let mounted = mountHistoryWindow("old" + suffix, replay: .original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let view = system.textView
        try #require(mounted.window.makeFirstResponder(view))
        let manager = system.undoManager
        manager.groupsByEvent = false
        defer { manager.groupsByEvent = true }
        system.selectedRange = NSRange(location: 0, length: 3)
        manager.beginUndoGrouping()
        paste(text, into: view)
        manager.endUndoGrouping()
        try #require(system.text.utf8.elementsEqual((text + suffix).utf8))
        manager.undo()
        await system.frameSyncTask?.value
        try #require(system.text.utf8.elementsEqual(("old" + suffix).utf8))
        system.selectedRange = NSRange(location: 0, length: 0)
        manager.redo()
        let caret = NSRange(location: text.utf16.count, length: 0)
        try requireVisible(caret, in: system, stage: "Immediate replacement")
        await system.frameSyncTask?.value
        try requireVisible(caret, in: system, stage: "Settled replacement")
        #expect(system.text.utf8.elementsEqual((text + suffix).utf8))
        #expect(mounted.document.text.utf8.elementsEqual((text + suffix).utf8))
    }
}
