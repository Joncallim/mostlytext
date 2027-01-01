import AppKit
import EditorCore
import Testing

extension OutlineActionOwnershipTests {
    /// The test host can run both synthetic inputs in one event. Give the
    /// earlier edit its own group. Let AppKit handle the actual Return.
    func prepareEarlierEdit(in window: NSWindow, editor: EditorTextSystem) async throws {
        try await waitFor { window.isKeyWindow && editor.textView.visibleRect.height > 0 }
        try #require(window.makeFirstResponder(editor.textView))
        editor.selectedRange = NSRange(location: editor.text.utf16.count, length: 0)
        let history = editor.undoManager
        try #require(history.groupingLevel == 0)
        try #require(history.groupsByEvent)
        do {
            history.groupsByEvent = false
            defer { history.groupsByEvent = true }
            history.beginUndoGrouping()
            defer { history.endUndoGrouping() }
            editor.textView.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        try #require(history.groupingLevel == 0)
        try #require(history.canUndo)
    }

    func sendReturn(to window: NSWindow, keyCode: UInt16 = 36) throws {
        let key = keyCode == 76 ? "\u{3}" : "\r"
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: keyCode == 76 ? .numericPad : [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode
        ))
        window.sendEvent(event)
    }

    /// The native field editor can commit a pending character and deliver
    /// an action to the same field during a single Return. Exercise both
    /// events through the real window, not a direct model invocation.
    func confirmFieldInput(_ value: String, in window: NSWindow, keyCode: UInt16 = 36) async throws {
        let field = try #require(window.firstResponder as? NSTextView)
        try #require(field.isFieldEditor)
        field.setMarkedText(value, selectedRange: NSRange(location: value.utf16.count, length: 0),
                            replacementRange: NSRange(location: 0, length: field.string.utf16.count))
        try #require(field.hasMarkedText())
        try sendReturn(to: window, keyCode: keyCode)
        try await waitFor { !field.hasMarkedText() }
        #expect(field.string == value)
        #expect(window.firstResponder === field)
    }
}
