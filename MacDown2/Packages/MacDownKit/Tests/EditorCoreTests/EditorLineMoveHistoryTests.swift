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
        let movedRange = (moved as NSString).range(of: "x" + second)
        var immediate: MovedSelection?
        try await boundary.moveSelection(in: system, window: window) {
            immediate = MovedSelection(source: system.text, selection: system.selectedRange, binding: text)
        }
        let captured = try #require(immediate)
        #expect(captured.source == moved)
        try #require(captured.selection == movedRange)
        #expect(captured.binding == moved)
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
        #expect(system.selectedRange == movedRange)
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

    private static func mount(_ text: String) -> EditorViewRealMountSupport.Mounted {
        EditorViewRealMountSupport.mount(
            initialText: text, identity: "line",
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 300)
        )
    }
}

private struct MovedSelection {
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
