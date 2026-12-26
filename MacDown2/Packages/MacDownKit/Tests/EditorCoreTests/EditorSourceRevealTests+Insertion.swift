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
