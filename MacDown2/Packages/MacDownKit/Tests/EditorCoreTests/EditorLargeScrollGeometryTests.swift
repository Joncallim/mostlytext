import AppKit
@testable import EditorCore
import Foundation
import SwiftUI
import Testing

@MainActor
@Suite("Large editor scroll geometry")
struct EditorLargeScrollGeometryTests {
    @Test("A million-unit editor reaches its tail by scrollbar and outline reveal", .timeLimit(.minutes(2)))
    // swiftlint:disable:next function_body_length
    func largeDocumentTailRemainsReachableAndFrameResetsAfterShrink() async throws {
        let line = String(repeating: "plain words ", count: 15) + "\n"
        let source = "# Top\n\n" + String(repeating: line, count: 5800) + "\n## Tail `omega`\n"
        try #require((source as NSString).length > ContentHeightMeter.estimationThreshold)
        let model = LargeScrollSourceBox(source)
        let identity = UUID().uuidString
        let store = EditorTextSystemStore()
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: .default, store: store
        ))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 320),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 320)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let scroll = try #require(system.textView.enclosingScrollView)
        scroll.frame = host.bounds
        system.textView.frame = NSRect(x: 0, y: 0, width: 800, height: 50000)
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        let tail = (source as NSString).range(of: "## Tail `omega`")
        let measured = system.measuredContentHeight
        let usage = system.layoutManager.usageBoundsForTextContainer.maxY
        #expect(measured >= usage, "The manual scroll frame must cover TextKit's estimated content")
        let repeatedStart = ContinuousClock.now
        for _ in 0 ..< 20 {
            system.syncFrameHeightToContent()
        }
        print("LARGE-FRAME-SYNC-REPEATED-20 \(ContinuousClock.now - repeatedStart)")
        let initialContainerWidth = try #require(system.textView.textContainer?.size.width)
        let bottomY = max(0, system.textView.frame.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: bottomY))
        scroll.reflectScrolledClipView(scroll.contentView)
        let manual = try await visibleTail(system: system, scroll: scroll, tail: tail)
        let manualVisible = try #require(manual,
                                         "Dragging the scrollbar to the bottom must expose the authored tail")
        #expect(NSIntersectionRange(manualVisible, tail).length > 0,
                "Dragging the scrollbar to the bottom must expose the authored tail")

        system.scrollToVisible(utf16Range: NSRange(location: 0, length: 5))
        system.revealSelection(utf16Range: tail, flash: false)
        let revealed = try #require(system.visibleUTF16Range)
        #expect(NSIntersectionRange(revealed, tail).length > 0)
        #expect(system.selectedRange == tail)

        window.setContentSize(NSSize(width: 1600, height: 320))
        host.frame.size.width = 1600
        scroll.frame.size.width = 1600
        system.textView.frame.size.width = 1600
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        let wideContainerWidth = try #require(system.textView.textContainer?.size.width)
        #expect(wideContainerWidth > initialContainerWidth)
        #expect(system.measuredContentHeight >= system.layoutManager.usageBoundsForTextContainer.maxY)
        let wideBottomY = max(0, system.textView.frame.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: wideBottomY))
        scroll.reflectScrolledClipView(scroll.contentView)
        let wideVisible = try await visibleTail(system: system, scroll: scroll, tail: tail)
        let settledWide = try #require(wideVisible,
                                       "After a width change, the current TextKit tail must remain reachable")
        #expect(NSIntersectionRange(settledWide, tail).length > 0)

        model.text = "short\n"
        system.setText(model.text)
        var shrank = false
        for _ in 0 ..< 25 {
            scroll.layoutSubtreeIfNeeded()
            if system.textView.frame.height < measured / 2 {
                shrank = true
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(shrank, "A new short source must shrink after layout settles")
        try await Task.sleep(for: .milliseconds(80))
        scroll.layoutSubtreeIfNeeded()
        #expect(system.textView.frame.height < measured / 2,
                "The replacement frame must stay short after another layout turn")
        #expect(Array(system.textView.string.utf16) == Array(model.text.utf16))
    }

    @Test("A distant source reveal keeps unrelated selections through the destination layout")
    func settledSourceRevealPreservesMultipleSelections() async throws {
        try await withLongDocument { system, scroll, model in
            let source = model.text
            let tail = (source as NSString).range(of: "## Tail `omega`")
            let ranges = [NSRange(location: 0, length: 2), NSRange(location: 8, length: 4)]
            system.selectionSet = EditorSelectionSet(ranges: ranges, primaryIndex: 1)
            let initial = system.selectionSet
            #expect(initial.ranges.count == 2)
            system.scrollToVisible(utf16Range: tail)
            try await Task.sleep(for: .milliseconds(120))
            scroll.layoutSubtreeIfNeeded()
            let settled = system.visibleUTF16Range
            if settled == nil {
                let clip = scroll.contentView.bounds
                let target = system.layoutFragmentFrame(atUTF16Location: tail.location)
                print("Distant reveal clip=\(clip) frame=\(system.textView.frame) "
                    + "target=\(String(describing: target)) attached=\(system.scrollView === scroll) "
                    + "offsets=\(model.scrollOffsets) visible=\(String(describing: system.visibleUTF16Range))")
            }
            let visible = try #require(settled)
            #expect(NSIntersectionRange(visible, tail) == tail)
            #expect(system.selectionSet == initial)
            system.scrollToVisible(utf16Range: ranges[0])
            try await Task.sleep(for: .milliseconds(120))
            scroll.layoutSubtreeIfNeeded()
            let returned = try #require(system.visibleUTF16Range)
            #expect(NSIntersectionRange(returned, ranges[0]) == ranges[0])
            #expect(system.selectionSet == initial)
            #expect(Array(system.textView.string.utf16) == Array(source.utf16))
        }
    }

    @Test("A frame sync after a distant jump keeps the actual text on screen")
    func frameSyncAfterMountedSelectionKeepsTheTargetVisible() async throws {
        try await withLongDocument { system, scroll, model in
            let window = try #require(scroll.window)
            window.displayIfNeeded()
            let tail = (model.text as NSString).range(of: "## Tail `omega`")
            let picks = [NSRange(location: 0, length: 2), NSRange(location: 8, length: 4)]
            system.selectionSet = EditorSelectionSet(ranges: picks, primaryIndex: 1)
            let initial = system.selectionSet
            model.scrollOffsets.removeAll()
            system.scrollToVisible(utf16Range: tail)
            let reported = system.topVisibleUTF16Offset
            #expect(reported > 0)
            #expect(model.scrollOffsets == [reported])

            // The selection delegate normally requests this on a later turn.
            // Exercise the ordering without waiting for the scheduled task.
            system.syncFrameHeightToContent()
            system.textView.layoutSubtreeIfNeeded()
            let visible = try #require(system.visibleUTF16Range)
            #expect(NSIntersectionRange(visible, tail) == tail)
            #expect(system.topVisibleUTF16Offset == reported)
            #expect(system.selectionSet == initial)
        }
    }

    @Test("Preview receives the settled top line during a distant source reveal")
    func sourceRevealReportsOnlyTheCurrentDestination() async throws {
        try await withLongDocument { system, scroll, model in
            let tail = (model.text as NSString).range(of: "## Tail `omega`")
            model.scrollOffsets.removeAll()
            system.scrollToVisible(utf16Range: tail)
            let destination = system.topVisibleUTF16Offset
            #expect(destination > 0)
            #expect(model.scrollOffsets == [destination])
            #expect(system.sourceReveal == nil)
            try await Task.sleep(for: .milliseconds(120))
            scroll.layoutSubtreeIfNeeded()
            let visible = try #require(system.visibleUTF16Range)
            #expect(NSIntersectionRange(visible, tail) == tail)
            #expect(model.scrollOffsets.last == system.topVisibleUTF16Offset)
            model.scrollOffsets.removeAll()
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
            #expect(model.scrollOffsets.last == 0)
        }
    }

    @Test("A new scroll during frame expansion supersedes the distant jump")
    func explicitScrollDuringFrameChange() async throws {
        try await withLongDocument { system, _, model in
            let tail = (model.text as NSString).range(of: "## Tail `omega`")
            let initialHeight = system.textView.frame.height
            var interrupted = false
            model.didLayout = {
                guard system.sourceReveal != nil, system.textView.frame.height > initialHeight else { return }
                model.didLayout = nil
                interrupted = true
                system.scrollOffset = 0
            }
            defer { model.didLayout = nil }
            system.scrollToVisible(utf16Range: tail)
            try #require(interrupted)
            #expect(system.scrollOffset < 100)
            #expect(system.sourceReveal == nil)
        }
    }

    @Test("A distant source reveal cannot change marked text, its selection or its range")
    func sourceRevealPreservesActiveComposition() async throws {
        try await withLongDocument { system, scroll, _ in
            let view = system.textView
            system.selectedRange = NSRange(location: 3, length: 0)
            view.setMarkedText("にほ", selectedRange: NSRange(location: 1, length: 0),
                               replacementRange: NSRange(location: NSNotFound, length: 0))
            try #require(view.hasMarkedText())
            defer { view.unmarkText() }
            let source = view.string
            let selection = system.selectedRange
            let markedRange = view.markedRange()
            let tail = (source as NSString).range(of: "## Tail `omega`")
            try #require(tail.location != NSNotFound)
            system.scrollToVisible(utf16Range: tail)
            try await Task.sleep(for: .milliseconds(120))
            scroll.layoutSubtreeIfNeeded()
            #expect(view.hasMarkedText())
            #expect(view.markedRange() == markedRange)
            #expect(system.selectedRange == selection)
            #expect(Array(view.string.utf16) == Array(source.utf16))
        }
    }

    private func withLongDocument(
        _ check: @MainActor (EditorTextSystem, NSScrollView, LargeScrollSourceBox) async throws -> Void
    ) async throws {
        let line = String(repeating: "plain words ", count: 15) + "\n"
        let source = "# Top\n\n" + String(repeating: line, count: 5800) + "\n## Tail `omega`\n"
        try #require((source as NSString).length > ContentHeightMeter.estimationThreshold)
        let model = LargeScrollSourceBox(source)
        let identity = UUID().uuidString
        let store = EditorTextSystemStore()
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: .default, store: store,
            onScrollChange: { model.scrollOffsets.append($0) },
            onLayoutChange: { model.didLayout?() }
        ))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 320),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 320)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let scroll = try #require(system.textView.enclosingScrollView)
        scroll.frame = host.bounds
        system.textView.frame = NSRect(x: 0, y: 0, width: 800, height: 50000)
        scroll.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()
        try await check(system, scroll, model)
    }

    private func visibleTail(system: EditorTextSystem, scroll: NSScrollView,
                             tail: NSRange) async throws -> NSRange? {
        for _ in 0 ..< 25 {
            scroll.layoutSubtreeIfNeeded()
            if let visible = system.visibleUTF16Range,
               NSIntersectionRange(visible, tail).length > 0 {
                return visible
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }
}

@MainActor
private final class LargeScrollSourceBox {
    var text: String
    var scrollOffsets: [Int] = []
    var didLayout: (() -> Void)?
    init(_ text: String) {
        self.text = text
    }
}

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
            #expect(system.visibleInsertion(after: edit, in: range) != nil)
            scroll.onNextRead = { system.cancelPendingExternalViewport() }
            #expect(system.visibleInsertion(after: edit, in: range) == nil)
            #expect(scroll.onNextRead == nil)
        }
    }

    private func withWindow(
        _ test: (EditorTextSystem, SourceRevealScrollView, NSRange) throws -> Void
    ) throws {
        let source = String(repeating: String(repeating: "plain words ", count: 15) + "\n", count: 5800)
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
