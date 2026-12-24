import AppKit
@testable import EditorCore
import Foundation
import SwiftUI
import Testing

@Suite("Source reveal ownership")
@MainActor
struct EditorSourceRevealTests {
    @Test("Navigation during the first viewport read cancels the longer jump")
    func replacesRevealBeforeLayout() throws {
        try withWindow { system, scroll, tail in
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

    @Test("New navigation during an immediate selection reveal wins without a late scroll")
    func cancelImmediateInsertion() throws {
        try withWindow { system, scroll, tail in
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
    func cancelWhileMeasuringInsertion() throws {
        try withWindow { system, scroll, tail in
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
    func cancellationInsideFinalRead() throws {
        try withWindow { system, scroll, _ in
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
    func anotherMountReportsImmediately() throws {
        try withWindow { system, scroll, _ in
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
    func redrawAtDocumentEnd() throws {
        try withWindow { system, scroll, _ in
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
    func resolvesHighlightViewportInPlace() throws {
        let line = String(repeating: "wrapped café 📖 ", count: 11) + "\r\n"
        try withWindow(line: line) { system, scroll, tail in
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
    func staleViewportCannotHideOversizeWork() throws {
        try withWindow { system, scroll, _ in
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

    private func withWindow(
        line: String = String(repeating: "plain words ", count: 15) + "\n",
        _ test: (EditorTextSystem, SourceRevealScrollView, NSRange) throws -> Void
    ) throws {
        let source = String(repeating: line, count: 5800)
            + "\n## Destination\n"
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: source, configuration: .default)
        let scroll = SourceRevealScrollView(frame: NSRect(x: 0, y: 0, width: 800, height: 320))
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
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
        try test(system, scroll, (source as NSString).range(of: "## Destination"))
    }
}

@MainActor
private final class SourceRevealScrollView: NSScrollView {
    var onNextRead: (() -> Void)?

    override var contentView: NSClipView {
        get {
            let action = onNextRead
            onNextRead = nil
            action?()
            return super.contentView
        }
        set { super.contentView = newValue }
    }
}
