import AppKit
@testable import EditorCore
import Testing

extension EditorSourceRevealTests {
    @Test("Restoring a lower primary can correct the row while the native range stays on the first word")
    func correctOnlyTheOwnedPrimary() async throws {
        try await withWindow(repetitions: 200) { system, _, tail in
            let view = system.textView
            try #require(view.window?.makeFirstResponder(view) == true)
            let first = NSRange(location: 0, length: 5)
            let selection = EditorSelectionSet(ranges: [first, tail], primaryIndex: 1)
            system.selectionSet = selection
            system.scrollOffset = 0
            try #require(system.selectedRange == first)
            let reveal = try #require(system.beginSourceReveal(at: tail.location, restoring: selection))
            defer { system.finishSourceReveal(reveal) }
            system.settleImmediateInsertion(tail, during: reveal)
            #expect(system.scrollOffset > 100)
            #expect(system.selectionSet == selection && system.selectedRange == first)
        }
    }

    @Test("Resigning focus during the mount read cancels a history reveal before relocation")
    func leaveAnInactiveEditorAlone() async throws {
        try await withWindow { system, scroll, tail in
            let window = try #require(system.textView.window)
            try #require(window.makeFirstResponder(system.textView))
            let first = NSRange(location: 0, length: 5)
            let selection = EditorSelectionSet(ranges: [first, tail], primaryIndex: 1)
            system.selectionSet = selection
            system.scrollOffset = 0
            var retained: Bool?
            scroll.onNextRead = {
                _ = window.makeFirstResponder(nil)
                if let request = system.sourceReveal {
                    retained = system.ownsReveal(request)
                }
            }
            system.revealSource(tail, restoring: selection)
            try #require(scroll.onNextRead == nil && window.firstResponder !== system.textView)
            #expect(retained == false)
            #expect(system.scrollOffset < 100)
            #expect(system.sourceReveal == nil)
        }
    }

    enum Intervention: CaseIterable { case selection, scroll, focus }

    @Test("New input while recovering a wrapped primary wins", arguments: Intervention.allCases)
    func stopRestoringWhenSuperseded(_ action: Intervention) async throws {
        try await withWindow(controlsBounds: true, repetitions: 200) { system, scroll, tail in
            let view = system.textView
            let window = try #require(view.window)
            try #require(window.makeFirstResponder(view))
            let first = NSRange(location: 0, length: 5)
            let selection = EditorSelectionSet(ranges: [first, tail], primaryIndex: 1)
            system.selectionSet = selection
            system.scrollOffset = 0
            let reveal = try #require(system.beginSourceReveal(at: tail.location, restoring: selection))
            defer { system.finishSourceReveal(reveal) }
            let clip = try #require(scroll.contentView as? ReadingClipView)
            clip.onConstraint = {
                switch action {
                case .selection:
                    system.selectionSet = EditorSelectionSet(ranges: [first, tail], primaryIndex: 0)
                case .scroll:
                    system.scrollOffset = 0
                case .focus:
                    _ = window.makeFirstResponder(nil)
                }
            }
            system.settleImmediateInsertion(tail, during: reveal)
            try #require(clip.onConstraint == nil)
            #expect(system.scrollOffset < 100)
            #expect(system.selectionSet.primaryRange == (action == .selection ? first : tail))
        }
    }

    @Test("A newer scroll wins while locating an unwrapped primary", arguments: [false, true])
    func interruptUnwrappedPrimary(afterMeasurement: Bool) async throws {
        let line = String(repeating: "abcdefghij", count: 15) + "\n"
        try await withWindow(line: line, controlsBounds: true, repetitions: 24) { system, scroll, _ in
            var config = EditorConfiguration.default
            config.wrapsLines = false
            config.scrollsPastEnd = false
            system.apply(config)
            let view = system.textView
            try #require(view.window?.makeFirstResponder(view) == true)
            let clip = try #require(scroll.contentView as? ReadingClipView)
            let target = NSRange(location: 130, length: 1)
            let selection = EditorSelectionSet(ranges: [NSRange(location: 0, length: 2), target], primaryIndex: 1)
            system.selectionSet = selection
            view.frame.size = NSSize(width: 1800, height: 800)
            clip.scroll(to: .zero)
            let caret = try #require(system.insertionRect(target, in: scroll))
            try #require(caret.minX > clip.bounds.maxX && clip.bounds.contains(NSPoint(x: 1, y: caret.midY)))
            let reveal = try #require(system.beginSourceReveal(at: target.location, restoring: selection))
            var moved: NSPoint?
            let interrupt: @MainActor () -> Void = {
                clip.scroll(to: NSPoint(x: 0.125, y: 0))
                moved = clip.bounds.origin
            }
            clip.onConstraint = {
                if afterMeasurement {
                    clip.onRead = { scroll.onNextRead = interrupt }
                } else {
                    interrupt()
                }
            }
            defer {
                clip.onConstraint = nil
                clip.onRead = nil
                scroll.onNextRead = nil
                system.finishSourceReveal(reveal)
            }
            if afterMeasurement {
                system.revealColumn(target, at: target.location, owner: .transaction(reveal))
            } else {
                system.settleRestoredPrimary(target, during: reveal)
            }
            let newer = try #require(moved)
            try #require(newer != .zero)
            #expect(clip.bounds.origin == newer)
            #expect(system.selectionSet == selection)
        }
    }
}
