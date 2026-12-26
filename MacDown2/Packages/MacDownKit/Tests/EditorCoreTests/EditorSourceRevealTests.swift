import AppKit
@testable import EditorCore
import Foundation
import SwiftUI
import Testing

@Suite("Source reveal ownership")
@MainActor
struct EditorSourceRevealTests {
    @Test("Navigation during the first viewport read cancels the longer jump")
    func replacesRevealBeforeLayout() async throws {
        try await withWindow { system, scroll, tail in
            var interrupted = false
            scroll.onNextRead = {
                interrupted = true
                system.scrollOffset = 0
            }
            system.scrollToVisible(utf16Range: tail)
            #expect(interrupted)
            #expect(system.scrollOffset < 100)
            #expect(system.sourceReveal == nil)
        }
    }

    @Test("A newer scroll during animation setup wins and releases the original completion")
    func interruptedAnimationSetup() async throws {
        try await withWindow { system, scroll, tail in
            var interrupted = false
            var completions = 0
            @MainActor func onRead() {
                guard system.pendingCaretJump != nil else {
                    scroll.onNextRead = onRead
                    return
                }
                interrupted = true
                system.scrollOffset = 0
            }
            scroll.onNextRead = onRead
            system.revealSelection(utf16Range: tail, flash: false, animated: true) {
                completions += 1
            }
            try #require(interrupted)
            #expect(completions == 1)
            try await Task.sleep(for: .milliseconds(450))
            #expect(system.scrollOffset < 100)
            #expect(completions == 1)
            #expect(system.pendingCaretJump == nil)
        }
    }

    @Test("New navigation during an immediate selection reveal wins without a late scroll")
    func cancelImmediateInsertion() async throws {
        try await withWindow { system, scroll, tail in
            var completions = 0
            let target = NSRange(location: tail.location, length: 0)
            var interrupted = false
            scroll.onNextRead = {
                interrupted = true
                system.scrollOffset = 0
            }
            system.revealSelection(utf16Range: target, flash: false) { completions += 1 }
            try #require(interrupted)
            #expect(completions == 1)
            #expect(system.scrollOffset < 100)
            #expect(system.sourceReveal == nil)
        }
    }

    @Test("A replacement scroll cancels the insertion correction even with the same selection")
    func cancelWhileMeasuringInsertion() async throws {
        try await withWindow { system, scroll, tail in
            let target = NSRange(location: tail.location, length: 0)
            system.selectedRange = target
            system.scrollOffset = 0
            let reveal = try #require(system.beginSourceReveal(at: target.location))
            var interrupted = false
            scroll.onNextRead = {
                interrupted = true
                system.scrollOffset = 0
            }
            system.settleImmediateInsertion(target, during: reveal)
            try #require(interrupted)
            #expect(system.selectedRange == target)
            #expect(system.scrollOffset < 100)
            #expect(system.sourceReveal == nil)
        }
    }

    @Test("An invalidated position cannot be reported at the end of a jump")
    func cancellationInsideFinalRead() async throws {
        try await withWindow { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            var reports = 0
            coordinator.onScrollChange = { _ in reports += 1 }
            let reveal = EditorSourceReveal(scroll: scroll, revision: system.editRevision)
            reveal.observer = coordinator
            system.sourceReveal = reveal
            var interrupted = false
            scroll.onNextRead = {
                interrupted = true
                system.cancelPendingExternalViewport()
            }
            system.finishSourceReveal(reveal)
            #expect(interrupted)
            #expect(reports == 0)
            #expect(system.sourceReveal == nil)
        }
    }

    @Test("An old request cannot swallow the new editor's bounds notification")
    func anotherMountReportsImmediately() async throws {
        try await withWindow { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            var reports = 0
            coordinator.onScrollChange = { _ in reports += 1 }
            let old = EditorSourceReveal(scroll: NSScrollView(), revision: system.editRevision)
            system.sourceReveal = old
            coordinator.scrollViewDidScroll(Notification(
                name: NSView.boundsDidChangeNotification, object: scroll.contentView
            ))
            #expect(reports == 1)
            system.finishSourceReveal(old)
            #expect(reports == 1)
        }
    }

    @Test("Reentrant scroll cancels a visible end-of-file insertion before capture finishes")
    func redrawAtDocumentEnd() async throws {
        try await withWindow { system, scroll, _ in
            let view = system.textView
            try #require(view.window?.makeFirstResponder(view) == true)
            system.setText(String(view.string.dropLast()))
            let end = (view.string as NSString).length
            let insertion = NSRange(location: end, length: 0)
            system.revealSelection(utf16Range: insertion, flash: false)
            let range = try #require(system.visibleUTF16Range)
            try #require(NSMaxRange(range) == end)
            let edit = NSRange(location: end - 1, length: 1)
            let anchor = try #require(system.visibleInsertion(after: edit, in: range))
            // A newer measurement can arrive while checking the clip.
            let height = view.frame.height
            system.measuredContentHeight = 600
            scroll.onNextRead = {
                system.cancelPendingExternalViewport()
                system.measuredContentHeight = height
            }
            withExtendedLifetime(anchor) {
                system.applyMeasuredFrameHeight(scrollView: scroll)
            }
            #expect(scroll.onNextRead == nil)
            #expect(view.frame.height == height)
            scroll.onNextRead = { system.cancelPendingExternalViewport() }
            #expect(system.visibleInsertion(after: edit, in: range) == nil)
            #expect(scroll.onNextRead == nil)
        }
    }

    @Test("A mounted large viewport resolves full paragraphs without a second search for the clip edges")
    func resolvesHighlightViewportInPlace() async throws {
        let line = String(repeating: "wrapped café 📖 ", count: 11) + "\r\n"
        try await withWindow(line: line) { system, scroll, tail in
            for offset in [0, tail.location / 2, tail.location, 0] {
                system.scrollToVisible(utf16Range: NSRange(location: offset, length: 1))
                scroll.layoutSubtreeIfNeeded()
                system.layoutManager.textViewportLayoutController.layoutViewport()
                var searches = 0
                let measured = system.highlightViewport(limit: 65536) {
                    searches += 1
                    return system.visibleUTF16Range
                }
                let expected = try #require(system.visibleUTF16Range)
                #expect(measured == expected)
                #expect(searches == 0, "Resolved range at offset \(offset) should use the laid-out paragraphs")
                #expect(system.highlightViewport(limit: expected.length - 1) == nil)
            }
        }
    }

    @Test("The highlight budget counts paragraphs walked from a stale viewport")
    func staleViewportCannotHideOversizeWork() async throws {
        try await withWindow { system, scroll, _ in
            let controller = system.layoutManager.textViewportLayoutController
            controller.layoutViewport()
            let clip = scroll.contentView
            let origin = try #require(controller.viewportRange?.location)
            let first = system.contentStorage.offset(from: system.contentStorage.documentRange.location, to: origin)
            let current = clip.bounds.origin
            clip.scroll(to: NSPoint(x: current.x, y: current.y + 116))
            let expected = try #require(system.visibleUTF16Range)
            try #require(expected.location > first)
            try #require(controller.viewportRange?.location.compare(origin) == .orderedSame)
            var searches = 0
            let admitted = system.highlightViewport(limit: expected.length) {
                searches += 1
                return system.visibleUTF16Range
            }
            #expect(admitted == expected)
            #expect(searches == 1)
        }
    }
}

extension EditorSourceRevealTests {
    private func restoreLine(_ system: EditorTextSystem) throws {
        system.restoreReadingPosition(EditorViewportSnapshot(
            selectedRange: system.selectedRange, scrollOffset: 250,
            topVisibleUTF16Offset: 400, topVisibleFragmentOffset: 2
        ))
        try #require(system.isRestoringReadingPosition)
    }

    @Test("A session restore waits for usable bounds, then reports the measured line")
    func waitsForUsableBounds() async throws {
        try await withWindow(line: "row\n", controlsBounds: true) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            var reports: [Int] = []
            coordinator.onScrollChange = { reports.append($0) }
            let clip = try #require(scroll.contentView as? ReadingClipView)
            clip.pendingLayout = true
            try restoreLine(system)
            await system.frameSyncTask?.value
            try #require(clip.bounds.isEmpty && system.isRestoringReadingPosition)
            clip.pendingLayout = false
            coordinator.scrollViewDidScroll(Notification(name: NSView.boundsDidChangeNotification, object: clip))
            await system.frameSyncTask?.value
            #expect(!system.isRestoringReadingPosition)
            #expect(system.topVisibleUTF16Offset == 400)
            #expect(reports == [400])
        }
    }

    @Test("A single mouse wheel movement wins even when its bounds arrive first")
    func wheelDuringReading() async throws {
        try await withWindow(line: "row\n") { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            var reports: [Int] = []
            coordinator.onScrollChange = { reports.append($0) }
            try restoreLine(system)
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: 0, y: 700))
            let line = system.topVisibleUTF16Offset
            try #require(line > 0 && line != 400)
            coordinator.scrollViewDidScroll(Notification(name: NSView.boundsDidChangeNotification, object: clip))
            #expect(reports.isEmpty)
            coordinator.userDidScroll(Notification(name: NSScrollView.didLiveScrollNotification, object: scroll))
            await system.frameSyncTask?.value
            #expect(!system.isRestoringReadingPosition)
            #expect(system.topVisibleUTF16Offset == line)
            #expect(reports == [line])
        }
    }

    @Test("Navigation during the final clip read supersedes session layout")
    func navigationInsideRestore() async throws {
        try await withWindow(line: "row\n") { system, scroll, _ in
            try restoreLine(system)
            scroll.onNextRead = { system.scrollOffset = 0 }
            let settling = system.applyPendingExternalViewport()
            #expect(scroll.onNextRead == nil)
            #expect(!settling)
            await system.frameSyncTask?.value
            #expect(system.scrollOffset == 0)
            #expect(!system.isRestoringReadingPosition)
        }
    }

    @Test("A new scroll during mount wins over a pending pixel fallback")
    func navigationInsideOffset() async throws {
        try await withWindow(line: "row\n") { system, scroll, _ in
            system.pendingScrollOffset = 600
            scroll.onNextRead = { system.scrollOffset = 320 }
            system.applyPendingScrollOffset()
            #expect(scroll.onNextRead == nil)
            #expect(system.scrollOffset == 320)
            #expect(system.pendingScrollOffset == nil)
        }
    }

    @Test("A direct composition takes over even when the selection does not move")
    func compositionDuringRestore() async throws {
        try await withWindow(line: "row\n") { system, _, _ in
            let view = system.textView
            try #require(view.window?.makeFirstResponder(view) == true)
            let insertion = NSRange(location: 0, length: 0)
            system.selectedRange = insertion
            try restoreLine(system)
            let range = NSRange(location: NSNotFound, length: 0)
            view.setMarkedText("拼", selectedRange: insertion, replacementRange: range)
            try #require(view.hasMarkedText() && system.selectedRange == insertion)
            #expect(!system.isRestoringReadingPosition)
            view.setMarkedText("", selectedRange: insertion, replacementRange: range)
            await system.frameSyncTask?.value
            #expect(!view.hasMarkedText() && !system.isRestoringReadingPosition)
            #expect(system.scrollOffset == 0)
        }
    }

    func withWindow(
        line: String = String(repeating: "plain words ", count: 15) + "\n",
        controlsBounds: Bool = false,
        repetitions: Int = 5800,
        _ test: @MainActor (EditorTextSystem, SourceRevealScrollView, NSRange) async throws -> Void
    ) async throws {
        let source = String(repeating: line, count: repetitions)
            + "\n## Destination\n"
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: source, configuration: .default)
        let scroll = SourceRevealScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 320))
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        if controlsBounds {
            scroll.contentView = ReadingClipView(frame: scroll.bounds)
        }
        window.contentView = scroll
        scroll.documentView = system.textView
        system.scrollView = scroll
        system.textView.frame = scroll.bounds
        window.orderFront(nil)
        defer {
            scroll.onNextRead = nil
            window.orderOut(nil)
            window.close()
            system.prepareForDeallocation()
        }
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        try #require(system.scrollView === scroll && system.textView.window === window)
        try await test(system, scroll, (source as NSString).range(of: "## Destination"))
    }
}

private extension EditorSourceRevealTests {
    enum Handoff: CaseIterable { case pixel, source, navigation, prefixed, shortened }

    @Test("Switching panes before first layout keeps the reader's latest request", arguments: Handoff.allCases)
    func switchWhileReading(_ handoff: Handoff) async throws {
        try await withWindow(line: "row\n") { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            if [.source, .prefixed, .shortened].contains(handoff) {
                try restoreLine(system)
                if handoff != .source {
                    let text = handoff == .prefixed ? "x" + system.text : String(repeating: "row\n", count: 100)
                    system.replaceTextFromExternal(
                        text,
                        preserving: system.requestedOrVisiblePosition(),
                        clearUndo: true
                    )
                    #expect(system.requestedOrVisiblePosition().topVisibleUTF16Offset == nil)
                    #expect(system.requestedOrVisiblePosition().scrollOffset == 250)
                }
            } else {
                system.pendingScrollOffset = 600
                system.restoreViewportOnMount()
            }
            try #require(system.isRestoringReadingPosition && system.scrollOffset == 0)
            if handoff == .navigation {
                system.scrollOffset = 320
            }
            let target = system.requestedOrVisiblePosition()
            EditorView.dismantleNSView(scroll, coordinator: coordinator)
            #expect(system.scrollView == nil)
            #expect(system.scrollOffset == target.scrollOffset)
            if handoff == .source {
                #expect(system.requestedOrVisiblePosition().topVisibleUTF16Offset == 400)
            }
            system.scrollView = scroll
            let current = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            system.restoreViewportOnMount()
            current.editorAttachmentDidChange()
            await system.frameSyncTask?.value
            #expect(!system.isRestoringReadingPosition)
            if handoff == .source {
                #expect(system.topVisibleUTF16Offset == 400)
            } else {
                let expected: CGFloat = switch handoff {
                case .navigation: 320
                case .pixel: 600
                default: 250
                }
                #expect(system.scrollOffset == expected)
            }
        }
    }

    @Test("A late teardown cannot detach the new editor when reading the old clip")
    func newerMountDuringDismantle() async throws {
        try await withWindow(line: "row\n", controlsBounds: true) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            let newer = NSScrollView()
            let clip = try #require(scroll.contentView as? ReadingClipView)
            clip.onRead = { system.scrollView = newer }
            EditorView.dismantleNSView(scroll, coordinator: coordinator)
            #expect(clip.onRead == nil)
            #expect(system.scrollView === newer)
        }
    }
}
