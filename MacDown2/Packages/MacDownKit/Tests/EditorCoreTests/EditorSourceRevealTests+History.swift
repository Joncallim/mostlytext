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
}
