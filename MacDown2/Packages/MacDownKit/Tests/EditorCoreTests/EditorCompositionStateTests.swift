import AppKit
@testable import EditorCore
import Foundation
import Testing

/// Marked-text (IME / dead-key) edits and edits that leave the primary range alone post no `didChange`, so derived
/// state went stale: a cancelled composition over a selection left the line index wrong (a later line command
/// crashed or deleted the wrong text), a cached secondary caret outlived the text it pointed into (the next arrow
/// key crashed), and Undo during a composition corrupted or crashed.
@MainActor
struct EditorCompositionStateTests {
    private let support = EditingAssistIntegrationSupport.self
    private let unset = NSRange(location: NSNotFound, length: 0)

    private func mounted(_ text: String) -> (system: EditorTextSystem, window: NSWindow) {
        let system = support.makeSystem(text: text)
        let window = support.mountInWindow(system)
        _ = support.makeCoordinator(system: system)
        return (system, window)
    }

    @Test func aCancelledCompositionOverASelectionLeavesTheLineIndexCorrect() {
        let (system, window) = mounted("a\nb\nc\nd")
        defer { window.orderOut(nil) }
        system.textView.setSelectedRange(NSRange(location: 0, length: 3))

        system.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: unset)
        system.textView.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: unset)
        system.textView.unmarkText()

        #expect(system.lineIndex == EditorLineIndex(text: system.text as NSString))
        system.textView.setSelectedRange(NSRange(location: 2, length: 0))
        system.moveLinesDown() // used to raise NSRangeException on the stale index
        #expect(system.lineIndex == EditorLineIndex(text: system.text as NSString))
    }

    @Test func aStaleSecondaryCaretIsDroppedWhenTheTextShrinksUnderIt() {
        let (system, window) = mounted("abc def")
        defer { window.orderOut(nil) }
        system.textView.setSelectedRange(NSRange(location: 3, length: 0))
        system.toggleSecondaryCaret(at: 7)

        system.textView.doCommand(by: #selector(NSResponder.deleteForward(_:)))

        let length = (system.text as NSString).length
        #expect(system.selectionSet.ranges.allSatisfy { NSMaxRange($0) <= length })
        system.textView.doCommand(by: #selector(NSResponder.moveLeft(_:))) // used to raise NSInvalidArgumentException
    }

    @Test func undoDuringACompositionEndsItAndUndoesTheEarlierEdit() {
        let (system, window) = mounted("hello world")
        defer { window.orderOut(nil) }
        window.makeFirstResponder(system.textView)
        system.textView.setSelectedRange(NSRange(location: 3, length: 0))
        system.textView.insertText("X", replacementRange: NSRange(location: 3, length: 0))
        #expect(system.text == "helXlo world")
        system.textView.setSelectedRange(NSRange(location: 5, length: 0))

        system.textView.setMarkedText("你", selectedRange: NSRange(location: 1, length: 0), replacementRange: unset)
        (system.textView as? EditorTextView)?.undo(nil)

        #expect(!system.textView.hasMarkedText())
        #expect(system.text == "hello world")
        #expect(system.lineIndex == EditorLineIndex(text: system.text as NSString))
    }
}

extension EditorCompositionStateTests {
    private func bind(_ system: EditorTextSystem, to source: String)
        -> (EditorView.Coordinator, EditingAssistIntegrationSupport.PublicationCounter) {
        let delegate = support.makeCoordinator(system: system)
        let (binding, model) = support.makeBinding()
        model.value = source
        delegate.textBinding = binding
        delegate.noteSynced(source)
        return (delegate, model)
    }

    @Test func repeatedMarkedEditsStaySeparateFromTypingAndReplayInBothDirections() async throws {
        let source = "👩🏻‍💻\r\n"
        let (system, window) = mounted(source)
        let (delegate, model) = bind(system, to: source)
        defer {
            window.orderOut(nil)
            withExtendedLifetime(delegate) {}
        }
        let view = system.textView
        try #require(window.makeFirstResponder(view))
        system.selectedRange = NSRange(location: source.utf16.count, length: 0)
        func settle(_ suffix: String) async throws {
            // Return to the actual app event loop between gestures. A
            // nested run loop can keep one event's undo group open.
            for _ in 0 ..< 100 where system.undoManager.groupingLevel > 0 {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(system.undoManager.groupingLevel == 0)
            let expected = source + suffix
            #expect(system.text.utf8.elementsEqual(expected.utf8))
            #expect(model.value.utf8.elementsEqual(expected.utf8))
            #expect(system.lineIndex == EditorLineIndex(text: expected as NSString))
            #expect(!view.hasMarkedText())
            #expect(view.undoManager === system.undoManager)
            #expect(NSMaxRange(view.selectedRange()) <= expected.utf16.count)
        }
        view.insertText("X", replacementRange: unset)
        try await settle("X")
        view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: unset)
        view.insertText("日本", replacementRange: unset)
        try await settle("X日本")
        view.insertText("Y", replacementRange: unset)
        try await settle("X日本Y")
        for _ in 0 ..< 2 {
            for suffix in ["X日本", "X", ""] {
                try #require(system.undoManager.canUndo)
                system.undoManager.undo()
                try await settle(suffix)
            }
            #expect(!system.undoManager.canUndo)
            for suffix in ["X", "X日本", "X日本Y"] {
                try #require(system.undoManager.canRedo)
                system.undoManager.redo()
                try await settle(suffix)
            }
            #expect(!system.undoManager.canRedo)
        }
        system.selectedRange = NSRange(location: system.text.utf16.count, length: 0)
        view.setMarkedText("β", selectedRange: NSRange(location: 1, length: 0), replacementRange: unset)
        view.unmarkText()
        try await settle("X日本Yβ")
    }

    @Test(arguments: [false, true], [false, true])
    func aPendingReloadPreemptsTheNextReplay(redo: Bool, marked: Bool) throws {
        let source = "hello world"
        let (system, window) = mounted(source)
        let (delegate, model) = bind(system, to: source)
        defer {
            window.orderOut(nil)
            withExtendedLifetime(delegate) {}
        }
        let view = system.textView
        try #require(window.makeFirstResponder(view))
        system.selectedRange = NSRange(location: 5, length: 0)
        if marked {
            view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: unset)
        }
        view.insertText("你好", replacementRange: unset)
        try #require(model.value == "hello你好 world")
        if redo {
            system.undoManager.undo()
            try #require(model.value == source)
            try #require(system.undoManager.canRedo)
        }
        // The reload is visible to the binding just before the editor's
        // pending render. An inverse must never address the new storage.
        model.value = "z"
        if redo {
            system.undoManager.redo()
        } else {
            system.undoManager.undo()
        }
        #expect(model.value == "z")
        #expect(system.text == "z")
        #expect(!system.undoManager.canRedo)
        #expect(!system.undoManager.canUndo)
        #expect(system.lineIndex == EditorLineIndex(text: "z"))
        system.selectedRange = NSRange(location: 1, length: 0)
        view.insertText("!", replacementRange: unset)
        #expect(model.value == "z!")
        system.undoManager.undo()
        #expect(model.value == "z")
        #expect(!system.undoManager.canUndo)
    }

    @Test func replacementFromInsideAnUndoActionRetiresItsOwnInverse() {
        let (system, window) = mounted("old text")
        defer { window.orderOut(nil) }
        let history = system.undoManager
        history.registerUndo(withTarget: system) { target in
            target.setText("z")
            target.undoManager.registerUndo(withTarget: target) { $0.setText("stale") }
        }
        history.undo()
        #expect(system.text == "z")
        #expect(!history.canUndo)
        #expect(!history.canRedo)
    }

    @Test(arguments: ["untouched", "marked", "replayed"])
    func discardingAViewWithPendingOrReplayedMarkedInputReleasesItsOwner(path: String) async throws {
        weak var owner: EditorTextSystem?
        weak var editor: NSTextView?
        weak var host: NSWindow?
        weak var manager: UndoManager?
        autoreleasepool {
            let store = EditorTextSystemStore()
            let system = store.system(for: "tab", initialText: "sample", configuration: .default)
            let window = support.mountInWindow(system)
            window.isReleasedWhenClosed = false
            window.makeFirstResponder(system.textView)
            owner = system
            manager = system.undoManager
            host = window
            editor = system.textView
            system.selectedRange = NSRange(location: 6, length: 0)
            if path != "untouched" {
                let caret = NSRange(location: 1, length: 0)
                system.textView.setMarkedText("か", selectedRange: caret, replacementRange: unset)
            }
            if path == "replayed" {
                system.textView.unmarkText()
                system.undoManager.undo()
                system.undoManager.redo()
            }
            window.makeFirstResponder(nil)
            window.contentView = nil
            store.evict("tab")
            window.close()
        }
        let started = ContinuousClock.now
        while editor != nil, started.duration(to: .now) < .seconds(3) {
            try await Task.sleep(for: .milliseconds(20))
        }
        print("Closed \(path) \(started.duration(to: .now)), host gone \(host == nil), manager gone \(manager == nil)")
        #expect(owner == nil)
        #expect(manager == nil)
        #expect(editor == nil)
    }
}
