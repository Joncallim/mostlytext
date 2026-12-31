import AppKit
@testable import EditorCore
import Foundation
@testable import Highlighting
import SwiftUI
import Testing
import Themes

@MainActor
@Suite("Caret visibility during Markdown redraw", .serialized)
struct ViewportCaretReflowTests {
    enum Scenario: CaseIterable {
        case paragraph, wrapped, readerScroll, focusChange
    }

    enum NotificationOrder: CaseIterable {
        case original, sameSelection, leaveAndReturn, explicitReselection
        case repeatedPaint, differentPresentation, differentPresentationBeforePaint

        var shouldRestore: Bool {
            self == .original || self == .sameSelection || self == .repeatedPaint
        }
    }

    @Test(arguments: Scenario.allCases)
    func finalColourCannotDisplaceTheVisibleInsertionPoint(_ scenario: Scenario) async throws {
        try await runReflow(scenario, order: .original)
    }

    @Test("Only new navigation or presentation cancels a measured insertion",
          arguments: [Scenario.paragraph, .wrapped], Array(NotificationOrder.allCases.dropFirst()))
    func repeatedNotifications(_ scenario: Scenario, _ order: NotificationOrder) async throws {
        try await runReflow(scenario, order: order)
    }

    @Test("A legacy scrollbar can hide and reappear while the edited paragraph reflows",
          arguments: Scenario.allCases)
    func autoHidingScroller(_ scenario: Scenario) async throws {
        try await runReflow(scenario, order: .original, legacyScroller: true)
    }

    private func runReflow(_ scenario: Scenario, order: NotificationOrder, legacyScroller: Bool = false) async throws {
        let marker = scenario == .wrapped ? "Final" : "\n\n## Final"
        let source = String(repeating: "plain words ", count: 25) + marker + "\n\n"
            + String(repeating: "ordinary paragraph\n", count: 53000)
        try await withEditor(source: source) { system, highlighter, model in
            if legacyScroller {
                let scroll = try #require(system.textView.enclosingScrollView)
                try #require(scroll.autohidesScrollers)
                scroll.scrollerStyle = .legacy
                scroll.tile()
                try #require(scroll.scrollerStyle == .legacy)
            }
            try await checkReflow(system, highlighter: highlighter, model: model, scenario: scenario, order: order)
        }
    }

    @Test("A low estimate between the plain and coloured redraws must not clamp the edited line",
          arguments: [true, false])
    func preserveEditedTailDuringMeasurement(cancel: Bool) async throws {
        let source = String(repeating: "ordinary paragraph\n", count: 53000) + "## Final\n"
        try await withEditor(source: source) { system, highlighter, _ in
            let session = try #require(highlighter.viewportSession)
            let painter = try #require(highlighter.viewportPainter)
            let view = system.textView
            let scroll = try #require(view.enclosingScrollView)
            await session.waitForPendingParse()
            let offset = (source as NSString).range(of: "Final").location
            let insertion = NSRange(location: offset, length: 0)
            system.revealSelection(utf16Range: insertion, flash: false)
            view.insertText("z", replacementRange: insertion)
            // Force the pending plain redraw before the parse can complete.
            painter.refreshAfterPublication(.invalidated)
            painter.paintVisible()
            let clip = scroll.contentView.bounds
            try #require(clip.minY > 4000)
            let before = try #require(system.visibleUTF16Range)
            try #require(NSLocationInRange(offset, before))
            if cancel {
                NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
            }
            // Model the transient drop seen in the mounted editor. Applying
            // this smaller document frame normally clamps the origin too.
            system.measuredContentHeight = clip.minY - 1500
            system.applyMeasuredFrameHeight(scrollView: scroll)
            if cancel {
                #expect(scroll.contentView.bounds.maxY < clip.minY)
            } else {
                #expect(scroll.contentView.bounds == clip)
                let after = try #require(system.visibleUTF16Range)
                #expect(NSLocationInRange(offset + 1, after))
            }
            await session.waitForPendingParse()
            #expect(view.selectedRange() == NSRange(location: offset + 1, length: 0))
        }
    }

    @Test("A missing viewport can defer final coverage once without keeping the insertion alive",
          arguments: [true, false])
    func missingViewportDuringFinalPaint(restored: Bool) async throws {
        let source = "## Final\n" + String(repeating: "ordinary paragraph\n", count: 53000)
        try await withEditor(source: source) { system, highlighter, _ in
            let session = try #require(highlighter.viewportSession)
            let painter = try #require(highlighter.viewportPainter)
            let scroll = try #require(system.scrollView)
            await session.waitForPendingParse()
            let publish = try #require(session.onPublication)
            session.onPublication = nil
            defer { session.onPublication = publish }
            let insertion = NSRange(location: 3, length: 0)
            system.selectedRange = insertion
            system.textView.insertText("z", replacementRange: insertion)
            painter.refreshAfterPublication(.invalidated)
            painter.paintVisible()
            try #require(system.redrawAnchor != nil)
            await session.waitForPendingParse()
            let before = painter.validationPassCount
            // Keep the physical text view and responder mounted while making
            // the editor's geometry temporarily unavailable to the painter.
            system.scrollView = nil
            defer { system.scrollView = scroll }
            painter.refreshAfterPublication(.parsed)
            try #require(painter.validationPassCount == before)
            if restored {
                system.scrollView = scroll
            }
            try await waitForViewportWork(while: system.redrawAnchor != nil)
            #expect(system.redrawAnchor == nil)
            #expect(!painter.hasPendingCoverageCheck)
            #expect(painter.validationPassCount == before + (restored ? 1 : 0))
        }
    }

    @Test("An edit that never had layout cannot arm a new height guard on a later theme redraw")
    func unmeasuredEditExpiresAfterPublication() async throws {
        let source = "## Final\n" + String(repeating: "ordinary paragraph\n", count: 53000)
        try await withEditor(source: source) { system, highlighter, _ in
            let session = try #require(highlighter.viewportSession)
            let painter = try #require(highlighter.viewportPainter)
            let scroll = try #require(system.scrollView)
            await session.waitForPendingParse()
            let insertion = NSRange(location: 3, length: 0)
            system.selectedRange = insertion
            system.textView.insertText("z", replacementRange: insertion)
            system.scrollView = nil
            defer { system.scrollView = scroll }
            painter.refreshAfterPublication(.invalidated)
            painter.paintVisible()
            await session.waitForPendingParse()
            try await waitForViewportWork(while: painter.hasPendingCoverageCheck)
            try #require(!painter.hasPendingCoverageCheck)
            system.scrollView = scroll
            let before = painter.validationPassCount
            session.invalidatePresentation()
            painter.paintVisible()
            #expect(painter.validationPassCount == before + 1)
            #expect(system.redrawAnchor == nil)
            #expect(system.selectedRange == NSRange(location: 4, length: 0))
            #expect(system.textView.window?.firstResponder === system.textView)
        }
    }

    private func withEditor(source: String,
                            perform: (EditorTextSystem, NeonSyntaxHighlighter, ReflowSource) async throws -> Void)
        async throws {
        let model = ReflowSource(source)
        let store = EditorTextSystemStore()
        let syntax = SyntaxHighlightStore()
        let identity = UUID().uuidString
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: .default, store: store
        ))
        let frame = NSRect(x: 0, y: 0, width: 550, height: 290)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        host.frame = frame
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { syntax.evictAll(); window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let view = system.textView
        let highlighter = try #require(syntax.highlighter(
            for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
        ) as? NeonSyntaxHighlighter)
        try #require(window.makeFirstResponder(view))
        try await perform(system, highlighter, model)
    }

    private func checkReflow(_ system: EditorTextSystem, highlighter: NeonSyntaxHighlighter,
                             model: ReflowSource, scenario: Scenario, order: NotificationOrder) async throws {
        let source = model.text
        let view = system.textView
        let scroll = try #require(view.enclosingScrollView)
        let container = try #require(view.textContainer)
        let session = try #require(highlighter.viewportSession)
        let painter = try #require(highlighter.viewportPainter)
        await session.waitForPendingParse()
        let heading = (source as NSString).range(of: "Final")
        let insertion = NSRange(location: heading.location, length: 0)
        try establishVisibleInsertion(insertion, in: system, scroll: scroll, container: container)
        scroll.contentView.postsBoundsChangedNotifications = false
        let publish = try #require(session.onPublication)
        let clip = scroll.contentView.bounds
        var displaced: NSRange?
        var wrappedCaret: CGRect?
        defer { session.onPublication = publish }
        session.onPublication = { reason in
            publish(reason)
            guard case .parsed = reason else { return }
            replaySelection(order, system: system)
            // Layout can substitute a new estimate without changing the clip.
            // Reflow a preceding paragraph during the same publication turn.
            container.size.width = 100
            displaced = system.visibleUTF16Range
            switch scenario {
            case .paragraph: break
            case .wrapped: wrappedCaret = system.insertionRect(view.selectedRange(), in: scroll)
            case .readerScroll: system.scrollOffset = clip.minY
            case .focusChange: view.window?.makeFirstResponder(nil)
            }
        }
        try await insert(insertion, into: system, session: session, painter: painter, order: order)
        let shifted = try #require(displaced)
        if scenario == .wrapped {
            let moved = try #require(wrappedCaret)
            try #require(moved.minY > clip.maxY)
            try #require(NSLocationInRange(insertion.location, shifted))
        } else {
            try #require(NSMaxRange(shifted) <= insertion.location)
        }
        try await waitForViewportWork(while: painter.hasPendingCoverageCheck)
        try #require(!painter.hasPendingCoverageCheck)
        let restore = order.shouldRestore && (scenario == .paragraph || scenario == .wrapped)
        try verifyPosition(system, insertion: insertion, scenario: scenario, originalClip: clip, restore: restore)
        #expect(view.selectedRange() == NSRange(location: insertion.location + 1, length: 0))
        #expect(model.text == (source as NSString).replacingCharacters(in: insertion, with: "z"))
        #expect(view.string == model.text)
    }
}

private extension ViewportCaretReflowTests {
    func replaySelection(_ order: NotificationOrder, system: EditorTextSystem) {
        let view = system.textView
        let current = view.selectedRange()
        switch order {
        case .sameSelection:
            view.setSelectedRange(current)
        case .leaveAndReturn:
            view.setSelectedRange(NSRange(location: current.location - 1, length: 0))
            view.setSelectedRange(current)
        case .explicitReselection:
            system.selectedRange = current
        default: break
        }
    }

    func insert(_ insertion: NSRange, into system: EditorTextSystem, session: MarkdownViewportSession,
                painter: MarkdownViewportPainter, order: NotificationOrder) async throws {
        let view = system.textView
        guard order == .repeatedPaint || order == .differentPresentation ||
            order == .differentPresentationBeforePaint else {
            view.insertText("z", replacementRange: insertion)
            await session.waitForPendingParse()
            return
        }
        let deliver = try #require(session.onPublication)
        session.onPublication = nil
        defer { session.onPublication = deliver }
        let origin = view.textContainerOrigin
        let clip = try #require(view.enclosingScrollView).contentView.bounds
        view.insertText("z", replacementRange: insertion)
        if order != .differentPresentationBeforePaint {
            // A queued refresh can paint before the edit's own invalidation arrives.
            painter.scheduleRefresh(redrawVisibleText: true)
            painter.paintVisible()
            try #require(system.redrawAnchor != nil)
        }
        if order != .repeatedPaint {
            session.invalidatePresentation()
        }
        deliver(.invalidated)
        painter.paintVisible()
        await session.waitForPendingParse()
        if order == .repeatedPaint {
            // SwiftUI may apply the same settings while awaiting colour.
            system.apply(.default)
            #expect(view.textContainerOrigin == origin)
            #expect(view.enclosingScrollView?.contentView.bounds == clip)
        }
        deliver(.parsed)
    }

    func verifyPosition(_ system: EditorTextSystem, insertion: NSRange, scenario: Scenario,
                        originalClip: CGRect, restore: Bool) throws {
        let view = system.textView
        let scroll = try #require(view.enclosingScrollView)
        let final = try #require(system.visibleUTF16Range)
        if scenario != .wrapped {
            #expect(NSLocationInRange(insertion.location + 1, final) == restore)
        }
        let caret = try #require(system.insertionRect(view.selectedRange(), in: scroll))
        if restore {
            #expect(caret.minY >= scroll.contentView.bounds.minY)
            #expect(caret.maxY <= scroll.contentView.bounds.maxY)
        } else {
            #expect(scroll.contentView.bounds.origin == originalClip.origin)
            #expect(caret.minY > scroll.contentView.bounds.maxY)
        }
    }
}

@MainActor
private final class ReflowSource {
    var text: String
    init(_ text: String) {
        self.text = text
    }
}

extension ViewportCaretReflowTests {
    @Test("One selection reveal keeps the caret visible when the scrollbar changes the wrap width",
          arguments: [130, 164, 550], [false, true])
    func immediateRevealAcrossScrollerTransition(width: Int, lockWidth: Bool) async throws {
        let source = String(repeating: "plain words ", count: 25) + "\n\n## Final\n\n"
            + String(repeating: "ordinary paragraph\n", count: 53000)
        let target = NSRange(location: (source as NSString).range(of: "Final").location, length: 0)
        try await withEditor(source: source) { system, highlighter, model in
            let view = system.textView
            let window = try #require(view.window)
            let host = try #require(window.contentView)
            let scroll = try #require(view.enclosingScrollView)
            let container = try #require(view.textContainer)
            let session = try #require(highlighter.viewportSession)
            scroll.scrollerStyle = .legacy
            scroll.tile()
            await session.waitForPendingParse()
            window.setContentSize(NSSize(width: width, height: 290))
            host.layoutSubtreeIfNeeded()
            system.scrollOffset = 295
            scroll.scrollerStyle = .overlay
            scroll.tile()
            window.setContentSize(NSSize(width: 550, height: 290))
            scroll.scrollerStyle = .legacy
            scroll.tile()
            try #require(scroll.scrollerStyle == .legacy)
            var completed = 0
            system.revealSelection(utf16Range: target, flash: false) { completed += 1 }
            if lockWidth {
                container.widthTracksTextView = false
            }
            try requireVisibleInsertion(target, system: system, scroll: scroll)
            #expect(system.selectedRange == target)
            #expect(completed == 1)
            #expect(model.text == source)
        }
    }

    private func establishVisibleInsertion(_ insertion: NSRange, in system: EditorTextSystem,
                                           scroll: NSScrollView, container: NSTextContainer) throws {
        // The attachment starts at zero height. Settle the full default
        // inset and wrapping width before measuring a redraw at a fixed clip.
        scroll.layoutSubtreeIfNeeded()
        system.apply(.default)
        try #require(scroll.frame.height > 0)
        let inset = EditorConfiguration.default.textInsets.height + scroll.frame.height
        try #require(system.textView.textContainerOrigin.y == inset)
        container.widthTracksTextView = false
        system.layoutManager.textViewportLayoutController.layoutViewport()
        system.textView.layoutSubtreeIfNeeded()
        let clip = scroll.contentView
        let initial = clip.bounds
        system.revealSelection(utf16Range: insertion, flash: false)
        let atReturn = clip.bounds
        let before = try #require(system.visibleUTF16Range)
        if !NSLocationInRange(insertion.location, before) {
            // Capture the first miss before another lookup can cause layout.
            let atRead = clip.bounds
            let caret = system.insertionRect(insertion, in: scroll)
            print("Initial jump", insertion, "visible", before, "clip", initial, atReturn, atRead,
                  "caret", caret as Any, "after measurement", clip.bounds, "width", container.size.width,
                  "selection", system.selectedRange)
        }
        try #require(NSLocationInRange(insertion.location, before))
        try requireVisibleInsertion(insertion, system: system, scroll: scroll)
    }

    private func requireVisibleInsertion(_ target: NSRange, system: EditorTextSystem, scroll: NSScrollView) throws {
        let visible = try #require(system.visibleUTF16Range)
        #expect(NSLocationInRange(target.location, visible))
        let caret = try #require(system.insertionRect(target, in: scroll))
        let bounds = scroll.contentView.bounds
        #expect(caret.height > 0)
        #expect(caret.minY >= bounds.minY)
        #expect(caret.maxY <= bounds.maxY)
        #expect(caret.minX >= bounds.minX && caret.minX < bounds.maxX)
    }
}
