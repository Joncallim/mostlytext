import AppKit
@testable import EditorCore
import Foundation
import Testing

@MainActor
@Suite(.serialized)
struct EditorOccurrenceHistoryTests {
    private static func mounted(_ original: String) -> EditorViewRealMountSupport.Mounted {
        EditorViewRealMountSupport.mount(
            initialText: original,
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300)
        )
    }

    private func type(_ value: String, in system: EditorTextSystem) {
        system.textView.insertText(value, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// A long replacement uses one native range. Its gaps still belong to the
    /// author. The very next keystroke after Undo must not delete those gaps.
    @Test(arguments: [2, 64, 65, 100])
    func typingAfterUndoOnlyReplacesTheOriginalOccurrences(count: Int) throws {
        let gap = " café 🦋 e\u{301}\r\n"
        let original = String(repeating: "cell" + gap, count: count)
        let mounted = Self.mounted(original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        let primary = count / 2
        system.selectedRange = NSRange(location: primary * (4 + gap.utf16.count), length: 4)
        try #require(system.selectAllOccurrences())
        let before = system.selectionSet
        try #require(before.count == count && before.primaryIndex == primary)

        type("X", in: system)
        let after = system.selectionSet
        try #require(after.count == count && after.primaryIndex == primary)
        try #require(system.text == String(repeating: "X" + gap, count: count))
        for _ in 0 ..< 2 {
            system.undoManager.undo()
            #expect(system.text == original && mounted.document.text == original)
            #expect(system.selectionSet == before)
            #expect(!system.undoManager.canUndo)
            system.undoManager.redo()
            #expect(system.selectionSet == after)
            #expect(!system.undoManager.canRedo)
        }
        system.undoManager.undo()
        type("Q", in: system)
        let expected = String(repeating: "Q" + gap, count: count)
        #expect(Array(system.text.utf8) == Array(expected.utf8))
        #expect(system.selectionSet == after)
        #expect(!system.undoManager.canRedo)
    }

    @Test func largeWrappedEditKeepsTheVisiblePrimaryInsteadOfTheLastOccurrence() async throws {
        let line = "cell-" + String(repeating: "abcdefghij", count: 999) + " end\n"
        let original = String(repeating: line, count: 100)
        try #require(original.utf8.count == 1_000_000)
        let mounted = Self.mounted(original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        system.selectedRange = NSRange(location: 0, length: 4)
        try #require(system.selectAllOccurrences())
        let before = system.selectionSet
        try #require(before.count == 100 && before.primaryIndex == 0)
        let initialVisible = try await firstLineVisible(system)
        try #require(initialVisible)

        type("X", in: system)
        let after = system.selectionSet
        try #require(after.count == 100 && after.primaryIndex == 0)
        let editedVisible = try await firstLineVisible(system)
        #expect(editedVisible)
        system.undoManager.undo()
        let restoredVisible = try await firstLineVisible(system)
        #expect(restoredVisible)
        #expect(system.selectionSet == before)
        type("Q", in: system)
        let expected = original.replacingOccurrences(of: "cell", with: "Q")
        #expect(system.text.utf8.count == expected.utf8.count)
        #expect(system.text.utf8.elementsEqual(expected.utf8))
    }

    private func firstLineVisible(_ system: EditorTextSystem) async throws -> Bool {
        try await Task.sleep(for: .milliseconds(100))
        system.layoutManager.textViewportLayoutController.layoutViewport()
        return system.textView.visibleRect.minY < 24
    }
}
