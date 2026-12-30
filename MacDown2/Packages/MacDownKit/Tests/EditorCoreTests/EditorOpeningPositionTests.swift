import AppKit
@testable import EditorCore
import Testing

@MainActor
struct EditorOpeningPositionTests {
    @Test(arguments: ["", "one", "🌱e\u{301}\r\nnext\nlast\r", String(repeating: "a\n", count: 501)])
    func defaultPointBelongsOnlyToTheNewSystem(_ text: String) {
        let store = EditorTextSystemStore()
        let editor = store.system(for: "opened", initialText: text, configuration: .default)
        #expect(editor.selectedRange == NSRange(location: 0, length: 0))
        #expect(editor.selectionSet.primaryRange == NSRange(location: 0, length: 0))
        #expect(editor.scrollOffset == 0)
        #expect(!editor.undoManager.canUndo)
        #expect(editor.text.utf8.elementsEqual(text.utf8))

        let saved = NSRange(location: text.utf16.count, length: 0)
        editor.selectedRange = saved
        let reused = store.system(for: "opened", initialText: "ignored", configuration: .default)
        #expect(reused === editor)
        #expect(reused.selectedRange == saved)
        #expect(reused.text.utf8.elementsEqual(text.utf8))
        #expect(!reused.undoManager.canUndo)
    }
}
