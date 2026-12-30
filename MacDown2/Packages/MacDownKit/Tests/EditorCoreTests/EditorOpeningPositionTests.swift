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

extension EditorOpeningPositionTests {
    @Test(arguments: [false, true])
    func jumpingPastANewlyWrappedParagraphPreservesTheEditCaret(typeAtSelection: Bool) throws {
        let initial = "# Heading\n\n**bold** paragraph\n\n"
            + String(repeating: "padding paragraph\n", count: 120)
            + "**tailbold**\n"
        let mounted = EditorViewRealMountSupport.mount(
            initialText: initial, contentRect: NSRect(x: 0, y: 0, width: 500, height: 250)
        )
        defer {
            EditorViewRealMountSupport.close(mounted)
            mounted.store.evictAll()
        }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let view = system.textView
        try #require(view.window === mounted.window)
        try #require(system.selectedRange == NSRange(location: 0, length: 0))
        // Complete the first display before editing. With an unlaid first
        // paragraph there is no previous wrapping for the jump to reuse.
        let first = (initial as NSString).range(of: "**bold**")
        system.scrollToVisible(utf16Range: first)
        view.layoutSubtreeIfNeeded()
        let before = try #require(system.visibleUTF16Range)
        try #require(NSIntersectionRange(before, first) == first)
        let insertion = NSRange(location: 3, length: 0)
        let prefix = String(repeating: "x", count: 800)
        if typeAtSelection {
            system.selectedRange = insertion
            view.insertText(prefix, replacementRange: NSRange(location: NSNotFound, length: 0))
        } else {
            view.insertText(prefix, replacementRange: insertion)
        }

        let expected = (initial as NSString).replacingCharacters(in: insertion, with: prefix)
        let tail = (expected as NSString).range(of: "**tailbold**")
        let selection = system.selectionSet
        system.scrollToVisible(utf16Range: tail)
        let visible = try #require(system.visibleUTF16Range)
        #expect(NSIntersectionRange(visible, tail) == tail)
        #expect(system.selectionSet == selection)
        #expect(system.sourceReveal == nil)
        #expect(view.string.utf8.elementsEqual(expected.utf8))
        #expect(mounted.document.text.utf8.elementsEqual(expected.utf8))
    }
}
