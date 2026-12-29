import AppKit
@testable import EditorCore
import Foundation
import SwiftUI
import Testing

/// Exercise the real automatic group boundary in the package runner.
/// The app target separately checks the same editor with one explicit
/// group per command so that it can always exercise the history itself.
@MainActor
struct EditorLineMoveHistoryTests {
    @Test(arguments: ["\r\n", "\n"])
    func aMovedSelectionReplacesOnlyItsNewLineAndUndoesTheNextKeystroke(first: String) async throws {
        let second = first == "\n" ? "\r\n" : "\n"
        let original = "x" + first + "y" + second + "z"
        let moved = "y" + first + "x" + second + "z"
        let movedRange = (moved as NSString).range(of: "x" + second)
        let afterTypingUndo = try Self.undoTypingAlone(in: moved, selected: movedRange)
        let mounted = Self.mount(original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let window = mounted.window
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        var text: String {
            mounted.document.text
        }
        let view = system.textView
        try #require(window.makeFirstResponder(view))
        system.selectedRange = (original as NSString).range(of: "x" + first)
        let manager = system.undoManager
        let boundary = LineMoveUndoBoundary()
        boundary.observe(manager)
        defer { NotificationCenter.default.removeObserver(boundary) }
        try #require(manager.groupsByEvent)
        try #require(manager.groupingLevel == 0)
        var immediate: MovedSelection?
        try await boundary.moveSelection(in: system, window: window) {
            immediate = MovedSelection(source: system.text, selection: system.selectedRange, binding: text)
        }
        try #require(immediate == MovedSelection(source: moved, selection: movedRange, binding: moved))
        try #require(mounted.store.existingSystem(for: "line") === system)
        try #require(system.undoManager === manager)
        try #require(window.firstResponder === view)
        try #require(system.selectedRange == movedRange)
        try #require(text == moved && system.text == moved)
        view.insertText("R", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(system.text == "y" + first + "Rz")
        #expect(text == system.text)
        manager.undo()
        #expect(system.text == moved)
        #expect(text == moved)
        #expect(system.selectedRange == afterTypingUndo)
        manager.undo()
        #expect(system.text == original)
        #expect(text == original)
        #expect(system.lineIndex == EditorLineIndex(text: original as NSString))
        #expect(system.selectedRange == (original as NSString).range(of: "x" + first))
        manager.redo()
        #expect(system.text == moved && text == moved)
        #expect(system.selectedRange == movedRange)
        manager.redo()
        #expect(system.text == "y" + first + "Rz" && text == system.text)
    }

    /// The package helper can leave a caret at the end of restored
    /// text where the foreground app selects the range. Compare only
    /// the separate typing step with a window that never moved a line.
    private static func undoTypingAlone(in text: String, selected: NSRange) throws -> NSRange {
        let control = mount(text)
        defer { EditorViewRealMountSupport.close(control) }
        let system = try #require(control.store.existingSystem(for: control.identity))
        try #require(control.window.makeFirstResponder(system.textView))
        system.selectedRange = selected
        system.textView.insertText("R", replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(system.text == (text as NSString).replacingCharacters(in: selected, with: "R"))
        system.undoManager.undo()
        try #require(system.text == text && control.document.text == text)
        let restored = system.selectedRange
        try #require(restored == selected || restored == NSRange(location: NSMaxRange(selected), length: 0))
        return restored
    }

    private static func mount(_ text: String) -> EditorViewRealMountSupport.Mounted {
        EditorViewRealMountSupport.mount(
            initialText: text, identity: "line",
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 300)
        )
    }
}

extension EditorLineMoveHistoryTests {
    @Test func moveUpRestoresTheWholeSelectionAndItsPrimaryOnEveryReplay() throws {
        let original = "aaa\nbbb\r\nccc\nddd\reee"
        let mounted = Self.mount(original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        let before = EditorSelectionSet(ranges: [
            NSRange(location: 5, length: 0), (original as NSString).range(of: "dd"),
        ], primaryIndex: 1)
        system.selectionSet = before
        try #require(system.moveLinesUp())
        let moved = "bbb\naaa\r\nddd\nccc\reee"
        let after = EditorSelectionSet(ranges: [
            NSRange(location: 1, length: 0), (moved as NSString).range(of: "dd"),
        ], primaryIndex: 1)
        try #require(system.selectionSet == after)
        try #require(Array(system.text.utf8) == Array(moved.utf8))
        for _ in 0 ..< 2 {
            system.undoManager.undo()
            #expect(system.selectionSet == before)
            #expect(system.text == original && mounted.document.text == original)
            #expect(!system.undoManager.canUndo)
            system.undoManager.redo()
            #expect(system.selectionSet == after)
            #expect(system.text == moved && mounted.document.text == moved)
            #expect(!system.undoManager.canRedo)
        }
        EditorViewRealMountSupport.pushModelText("z", into: mounted)
        system.undoManager.undo()
        #expect(system.text == "z" && mounted.document.text == "z")
        #expect(!system.undoManager.canUndo && !system.undoManager.canRedo)
        #expect(NSMaxRange(system.selectedRange) <= 1)
    }

    @Test func caretMoveDoesNotRecordABoundaryNoOpOrAnEditWithUndoDisabled() throws {
        let mounted = Self.mount("ab\r\ncd")
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        system.selectedRange = NSRange(location: 1, length: 0)
        let manager = system.undoManager
        #expect(!system.moveLinesUp())
        #expect(!manager.canUndo)
        try #require(system.moveLinesDown())
        #expect(system.selectedRange == NSRange(location: 5, length: 0))
        #expect(!system.moveLinesDown())
        manager.undo()
        #expect(!manager.canUndo)
        #expect(system.selectedRange == NSRange(location: 1, length: 0))
        manager.redo()
        #expect(system.selectedRange == NSRange(location: 5, length: 0))
        manager.removeAllActions()
        manager.disableUndoRegistration()
        defer { manager.enableUndoRegistration() }
        #expect(system.moveLinesUp())
        #expect(!manager.canUndo)
    }

    @Test(arguments: [false, true])
    func replacementBeforeOrDuringMoveDoesNotSelectForeignText(inFlight: Bool) throws {
        let mounted = Self.mount("x\r\ny\nz")
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        system.selectedRange = NSRange(location: 0, length: 3)
        let replacement = "ABCDE!"
        if inFlight {
            system.preEditObserver = { [weak system] _, _, _ in
                system?.preEditObserver = nil
                mounted.document.text = replacement
            }
            defer { system.preEditObserver = nil }
            #expect(!system.moveLinesDown())
        } else {
            mounted.document.text = replacement
            #expect(!system.moveLinesDown())
        }
        let manager = system.undoManager
        try #require(system.text == replacement && mounted.document.text == replacement)
        #expect(!manager.canUndo && !manager.canRedo)
        #expect(system.selectionSet.ranges.count == 1 && system.selectedRange.length == 0)
        let selection = system.selectedRange
        try #require(selection.location <= replacement.utf16.count)
        let caret = NSRange(location: selection.location, length: 0)
        let typed = (replacement as NSString).replacingCharacters(in: caret, with: "Q")
        system.textView.insertText("Q", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(system.text == typed && mounted.document.text == typed)
        manager.undo()
        #expect(system.text == replacement && mounted.document.text == replacement)
        #expect(!manager.canUndo)
    }

    @Test(arguments: [false, true])
    func replayDoesNotOverrideAnAdjacentEditInTheSameGroup(continueTyping: Bool) throws {
        let mounted = Self.mount("aa\nbb\ncc")
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        system.selectedRange = NSRange(location: 0, length: 2)
        let manager = system.undoManager
        manager.groupsByEvent = false
        defer { manager.groupsByEvent = true }
        manager.beginUndoGrouping()
        let moved = system.moveLinesDown()
        system.selectedRange = NSRange(location: 8, length: 0)
        system.textView.insertText("Z", replacementRange: NSRange(location: NSNotFound, length: 0))
        manager.endUndoGrouping()
        let suffix = "bb\naa\nccZ"
        try #require(moved && system.text == suffix)
        func type(_ letter: String) {
            manager.beginUndoGrouping()
            defer { manager.endUndoGrouping() }
            system.textView.insertText(letter, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        if continueTyping {
            type("W")
        }
        let expected = continueTyping ? suffix + "W" : suffix
        try #require(system.text == expected)
        manager.undo()
        let separate = manager.canUndo
        if separate {
            try #require(continueTyping && system.text == suffix)
            manager.undo()
        }
        #expect(!manager.canUndo)
        #expect(system.text == "aa\nbb\ncc")
        #expect(system.selectedRange == NSRange(location: 0, length: 2))
        manager.redo()
        if separate {
            manager.redo()
        }
        #expect(!manager.canRedo)
        #expect(system.text == expected)
        #expect(system.selectedRange == NSRange(location: expected.utf16.count, length: 0))
        type("Q")
        #expect(system.text == expected + "Q")
        #expect(mounted.document.text == expected + "Q")
    }
}

private struct MovedSelection: Equatable {
    let source: String
    let selection: NSRange
    let binding: String
}

/// Run the editor command on the main default loop. A nested
/// loop inside the test can dispatch events without ever letting AppKit
/// close the outer Undo group. Observe that close before typing again.
@MainActor
private final class LineMoveUndoBoundary: NSObject {
    private var opened = 0
    private var closed = 0

    func observe(_ manager: UndoManager) {
        NotificationCenter.default.addObserver(
            self, selector: #selector(didOpen), name: .NSUndoManagerDidOpenUndoGroup, object: manager
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(didClose), name: .NSUndoManagerDidCloseUndoGroup, object: manager
        )
    }

    @objc private func didOpen(_: Notification) {
        opened += 1
    }

    @objc private func didClose(_: Notification) {
        closed += 1
    }

    private var move: (() -> Bool)?
    private var moved: Bool?

    @objc private func performMove() {
        moved = move?()
        move = nil
    }

    func moveSelection(in system: EditorTextSystem, window: NSWindow, capture: @escaping () -> Void) async throws {
        let manager = system.undoManager
        let deadline = ContinuousClock.now + .seconds(1)
        move = {
            guard window.firstResponder === system.textView else { return false }
            guard system.moveLinesDown() else { return false }
            capture()
            return true
        }
        defer {
            RunLoop.main.cancelPerformSelectors(withTarget: self)
            move = nil
        }
        RunLoop.main.perform(#selector(performMove), target: self, argument: nil, order: 0, modes: [.default])
        // Wake an idle application. Posting an event alone is not evidence
        // that the command ran or that the manager finished grouping it.
        if let application = NSApp, application.isRunning, let event = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, subtype: 0, data1: 0, data2: 0
        ) {
            application.postEvent(event, atStart: false)
        }
        while moved == nil || manager.groupingLevel > 0 {
            guard ContinuousClock.now < deadline else { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(moved == true)
        try #require(opened > 0 && closed == opened, "Opened \(opened), closed \(closed)")
        try #require(manager.groupingLevel == 0)
    }
}

extension EditorLineMoveHistoryTests {
    @Test(arguments: [false, true])
    func groupTransformsKeepTheUntouchedCaretOnUndoAndRedo(dedupe: Bool) throws {
        let original = dedupe ? "a\na\nx\nb" : "zz\naa\nmm\nxx\nkk\nyy\nbb"
        let result = dedupe ? "a\nx\nb" : "aa\nzz\nmm\nxx\nkk\nbb\nyy"
        let mounted = Self.mount(original)
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        let before = EditorSelectionSet(ranges: dedupe ? [
            NSRange(location: 0, length: 3), NSRange(location: 6, length: 0),
        ] : [
            NSRange(location: 0, length: 5), NSRange(location: 10, length: 0), NSRange(location: 15, length: 5),
        ], primaryIndex: dedupe ? 0 : 1)
        let after = EditorSelectionSet(ranges: (dedupe ? [0, 4] : [0, 10, 15]).map {
            NSRange(location: $0, length: 0)
        }, primaryIndex: dedupe ? 0 : 1)
        system.selectionSet = before
        let manager = system.undoManager
        let applied = dedupe ? system.dedupeLines() : system.sortLines()
        try #require(applied && system.text == result && mounted.document.text == result)
        try #require(system.selectionSet == after)
        for _ in 0 ..< 2 {
            manager.undo()
            #expect(system.text == original && mounted.document.text == original)
            #expect(system.selectionSet == before)
            #expect(!manager.canUndo)
            manager.redo()
            #expect(system.text == result && mounted.document.text == result)
            #expect(system.selectionSet == after)
            #expect(!manager.canRedo)
        }
        system.textView.insertText("v", replacementRange: NSRange(location: NSNotFound, length: 0))
        let typed = dedupe ? "va\nx\nvb" : "vaa\nzz\nmm\nxvx\nkk\nvbb\nyy"
        #expect(system.text == typed && mounted.document.text == typed)
    }
}

extension EditorLineMoveHistoryTests {
    @Test(arguments: [false, true])
    func lineGroupsDeclineStaleOrUnavailableEdits(dedupe: Bool) throws {
        let mounted = Self.mount("b\na\na\nc")
        defer { EditorViewRealMountSupport.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        try #require(mounted.window.makeFirstResponder(system.textView))
        let manager = system.undoManager
        func transform() -> Bool {
            dedupe ? system.dedupeLines() : system.sortLines()
        }
        system.selectedRange = NSRange(location: 2, length: 0)
        #expect(!transform())
        #expect(!manager.canUndo)
        system.selectedRange = NSRange(location: 0, length: 5)
        system.textView.isEditable = false
        #expect(!transform())
        #expect(!manager.canUndo)
        system.textView.isEditable = true
        system.preEditObserver = { [weak system] _, _, _ in
            system?.preEditObserver = nil
            mounted.document.text = "replacement"
        }
        defer { system.preEditObserver = nil }
        #expect(!transform())
        #expect(system.text == "replacement" && mounted.document.text == "replacement")
        #expect(!manager.canUndo && !manager.canRedo)
    }
}
