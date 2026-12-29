import AppKit
@testable import EditorCore
import Foundation
import Testing
import TextSearch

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
        let started = ContinuousClock.now
        type("X", in: system)
        let elapsed = started.duration(to: .now)
        print("Wrapped 100-occurrence replacement in the mounted editor: \(elapsed)")
        let after = system.selectionSet
        try #require(after.count == 100 && after.primaryIndex == 0)
        let editedVisible = try await firstLineVisible(system)
        #expect(editedVisible)
        system.undoManager.undo()
        let restoredVisible = try await firstLineVisible(system)
        #expect(restoredVisible)
        #expect(system.selectionSet == before)
        system.undoManager.redo()
        let redoneVisible = try await firstLineVisible(system)
        #expect(redoneVisible)
        #expect(system.selectionSet == after)
        system.undoManager.undo()
        #expect(system.selectionSet == before)
        type("Q", in: system)
        let expected = original.replacingOccurrences(of: "cell", with: "Q")
        #expect(system.text.utf8.count == expected.utf8.count)
        #expect(system.text.utf8.elementsEqual(expected.utf8))
    }

    private func wrappedOccurrences(atEnd: Bool) -> String {
        let run = String(repeating: "abcdefghijklmnop", count: atEnd ? 561 : 624)
        let rows = atEnd ? 99 : 100
        let tail = atEnd ? String(repeating: "abcdefgh ", count: 11110) + "cell" : ""
        return (0 ..< rows).map { "cell-" + String(format: "%03d", $0) + " " + run + " qwert\n" }
            .joined() + tail
    }

    @Test(arguments: [false, true])
    func replacementAndHistoryKeepTheLowerPrimaryOnItsWrappedRow(atEnd: Bool) async throws {
        let original = wrappedOccurrences(atEnd: atEnd)
        try #require(original.utf8.count == (atEnd ? 990_202 : 1_000_000))
        let mounted = EditorViewRealMountSupport.mount(
            initialText: original,
            contentRect: NSRect(x: 0, y: 0, width: atEnd ? 376 : 375, height: atEnd ? 489 : 491)
        )
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        let scroll = try #require(system.scrollView)
        let originalRow = NSRange(location: atEnd ? 990_198 : 590_000, length: 4)
        let typedRow = NSRange(location: atEnd ? 989_902 : 589_824, length: 0)

        func isVisible(_ expected: NSRange) async throws -> Bool {
            try await Task.sleep(for: .milliseconds(100))
            system.textView.layoutSubtreeIfNeeded()
            let primary = system.selectionSet.primaryRange
            let caret = try #require(system.insertionRect(primary, in: scroll))
            let visible = scroll.contentView.bounds
            print("Primary after reflow \(primary) caret=\(caret) clip=\(visible)")
            return primary == expected && caret.minY >= visible.minY - 0.5 && caret.maxY <= visible.maxY + 0.5
        }

        if atEnd {
            try await selectEndOfDocument(system)
        } else {
            system.revealSelection(utf16Range: NSRange(location: originalRow.location, length: 0), flash: false)
            system.selectedRange = originalRow
        }
        try #require(system.selectAllOccurrences())
        let before = system.selectionSet
        try #require(before.primaryIndex == (atEnd ? 99 : 59) && before.count == 100)
        let initial = try await isVisible(originalRow)
        try #require(initial)
        type("X", in: system)
        let edited = try await isVisible(typedRow)
        #expect(edited)
        if atEnd {
            try checkFinalParagraph(system, primary: typedRow)
        }
        system.undoManager.undo()
        let undid = try await isVisible(originalRow)
        #expect(undid)
        #expect(system.selectionSet == before)
        system.undoManager.redo()
        let redid = try await isVisible(typedRow)
        #expect(redid)
        #expect(system.text.utf8.elementsEqual(original.replacingOccurrences(of: "cell", with: "X").utf8))
    }

    private func selectEndOfDocument(_ system: EditorTextSystem) async throws {
        // Finish the first window layout before sending navigation.
        try await Task.sleep(for: .milliseconds(300))
        system.textView.moveToEndOfDocument(nil)
        try await Task.sleep(for: .milliseconds(100))
        for _ in 0 ..< 4 {
            system.textView.moveLeftAndModifySelection(nil)
        }
    }

    /// Blank space below the last row cannot make all the earlier
    /// paragraphs candidates for firstRect during drawing.
    private func checkFinalParagraph(_ system: EditorTextSystem, primary: NSRange) throws {
        let view = try #require(system.textView as? EditorTextView)
        let span = try #require(view.caretParagraphs(in: system))
        #expect(span.upperBound == primary.location)
        #expect(span.location == 889_911)
        #expect(system.selectionSet.ranges.dropLast().allSatisfy { $0.location < span.location })
    }

    private func firstLineVisible(_ system: EditorTextSystem) async throws -> Bool {
        try await Task.sleep(for: .milliseconds(100))
        system.layoutManager.textViewportLayoutController.layoutViewport()
        return system.textView.visibleRect.minY < 24
    }
}

extension EditorOccurrenceHistoryTests {
    @Test(arguments: [2, 65])
    func emptyMatchesCannotReplaceTheRedoStack(count: Int) async throws {
        let original = (0 ..< count).map(String.init).joined(separator: "\n")
        let mounted = Self.mounted(original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        let model = EditorFindModel(query: "(?m)^", options: SearchOptions(isRegex: true))
        await model.updateMatches(in: original)
        let empty = try #require(model.replaceAllTransaction(with: ""))
        try #require(empty.replacements.count == count)
        system.selectedRange = NSRange(location: 1, length: 0)
        type("z", in: system)
        system.undoManager.undo()
        try #require(!system.undoManager.canUndo && system.undoManager.canRedo)
        let before = system.selectionSet
        let revision = system.contentRevision
        system.apply(empty)
        #expect(system.text == original && system.contentRevision == revision)
        #expect(system.selectionSet == before)
        #expect(!system.undoManager.canUndo && system.undoManager.canRedo)
    }

    @Test(arguments: [2, 65])
    func replayingAnInsertionAndDeletionKeepsAllBareCarets(count: Int) throws {
        let original = String(repeating: "ø\r\n", count: count)
        let mounted = Self.mounted(original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        let before = EditorSelectionSet(
            ranges: (0 ..< count).map { NSRange(location: $0 * 3, length: 0) }, primaryIndex: 1
        )
        system.selectionSet = before
        type("z", in: system)
        let after = system.selectionSet
        try #require(after.count == count && after.primaryIndex == 1)
        system.undoManager.undo()
        #expect(system.selectionSet == before)
        system.undoManager.redo()
        try #require(system.selectionSet == after)
        system.textView.deleteBackward(nil)
        #expect(system.selectionSet == before && system.text == original)
        system.undoManager.undo()
        #expect(system.text == String(repeating: "zø\r\n", count: count))
        #expect(system.selectionSet == after)
    }
}
