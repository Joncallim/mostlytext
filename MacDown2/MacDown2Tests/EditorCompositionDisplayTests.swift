import AppKit
import AppSettings
@testable import EditorCore
import FileCore
import FileTree
import Foundation
import Highlighting
import JSONSupport
@testable import MacDown2
import MarkdownEngine
import OutlineUI
import Preview
import SwiftUI
import Testing
import Themes
import Workspace

extension DocumentEditorFindNavigationTests {
    @Test(arguments: [false, true], [false, true])
    func unchangedEditRetainsOnlyCurrentFindHighlights(paste: Bool, scoped: Bool) async throws {
        let coordinator = Self.makeCoordinator()
        let model = coordinator.makeWindowModel()
        let text = scoped ? "cat cat cat" : "cat cat"
        model.tabStore.newTab(document: FileDocument(text: text))
        let tab = try #require(model.tabStore.activeTab)
        let identity = tab.id.uuidString
        let editorStore = EditorTextSystemStore()
        let store = EditorFindModelStore()
        var live = text
        let split = Self.makeSplit(
            model: model, tab: tab, text: text, editorStore: editorStore, findStore: store,
            binding: Binding(get: { live }, set: { live = $0 })
        )
        let find = await Self.activeFindModel(in: store, identity: identity, query: "cat", text: text)
        let domain = NSRange(location: 0, length: 7)
        if scoped {
            find.options.searchesSelectionOnly = true
            try #require(await find.updateMatches(in: text, selection: domain))
        }
        _ = editorStore.system(for: identity, initialText: text, configuration: .default)
        // The shared Find dock owns the text-change observer. Mount the
        // production split so a test cannot pass without that connection.
        let (_, window) = Self.mountInWindow(AnyView(split))
        defer { window.contentView = nil; window.close() }
        let system = try #require(editorStore.existingSystem(for: identity))
        let view = try #require(system.textView as? EditorTextView)
        for _ in 0 ..< 100 where system.textChangeObserver == nil || find.isSearching {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(system.textChangeObserver != nil)
        let caret = NSRange(location: paste ? 3 : 7, length: 0)
        window.makeFirstResponder(view)
        system.selectedRange = caret
        split.applyFindHighlights(find, reveal: false)
        try #require(view.findMatches.count == 2)
        let index = find.currentIndex
        try repeatContent(system: system, view: view, paste: paste)
        #expect(system.text == text)
        #expect(system.selectedRange == caret)
        if scoped, !paste {
            #expect(find.searchDomainLost)
            #expect(find.matches.isEmpty)
            #expect(view.findMatches.isEmpty)
            return
        }
        #expect(find.searchDomain == (scoped ? domain : nil))
        #expect(find.matches.map(\.range.location) == [0, 4])
        #expect(view.findMatches == find.matches)
        #expect(view.currentFindMatchIndex == index)
        checkReplacement(system: system, view: view, paste: paste)
        #expect(live == (scoped ? "dog cat cat" : "dog cat"))
        #expect(system.text == live)
    }

    private func repeatContent(system: EditorTextSystem, view: EditorTextView, paste: Bool) throws {
        let marked = NSRange(location: NSNotFound, length: 0)
        if paste {
            system.selectedRange = .init(location: 0, length: 3)
            view.insertText("cat", replacementRange: marked)
        } else {
            view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: marked)
            try #require(view.hasMarkedText())
            view.setMarkedText("", selectedRange: .init(location: 0, length: 0), replacementRange: marked)
            try #require(!view.hasMarkedText())
        }
    }

    private func checkReplacement(system: EditorTextSystem, view: EditorTextView, paste: Bool) {
        // A real change to those bytes must still invalidate the ranges immediately.
        let marked = NSRange(location: NSNotFound, length: 0)
        system.selectedRange = .init(location: 0, length: 3)
        if paste {
            view.insertText("dog", replacementRange: marked)
        } else {
            view.setMarkedText("dog", selectedRange: .init(location: 3, length: 0), replacementRange: marked)
            view.unmarkText()
        }
        #expect(view.findMatches.isEmpty)
    }
}

extension DocumentEditorFindNavigationTests {
    @Test(arguments: [false, true])
    func statusRequestedDuringCompositionCountsOnlySettledText(commit: Bool) async throws {
        let store = EditorTextSystemStore()
        let id = UUID().uuidString
        var text = "cat cat"
        let editor = EditorView(
            text: Binding(get: { text }, set: { text = $0 }), identity: id, configuration: .default, store: store
        )
        let (_, window) = Self.mountInWindow(AnyView(editor))
        defer { window.contentView = nil; window.close() }
        let system = try #require(store.existingSystem(for: id))
        window.makeFirstResponder(system.textView)
        let initial = system.contentRevision
        system.selectedRange = NSRange(location: 7, length: 0)
        let marked = NSRange(location: NSNotFound, length: 0)
        system.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: marked)
        try #require(system.textView.hasMarkedText())
        system.requestDocumentMetrics()
        await system.metricsStore.settle()
        #expect(system.documentMetricsStore.metrics(for: initial) == nil)
        if commit {
            system.textView.unmarkText()
        } else {
            system.textView.setMarkedText("", selectedRange: .init(location: 0, length: 0), replacementRange: marked)
        }
        await system.metricsStore.settle()
        #expect(text == (commit ? "cat catに" : "cat cat"))
        #expect(system.text == text)
        #expect((initial == system.contentRevision) == !commit)
        let metrics = try #require(system.documentMetricsStore.metrics(for: system.contentRevision))
        #expect(metrics.characterCount == text.count)
        let length = text.utf16.count
        #expect(metrics.characterCount(in: .init(location: 0, length: length), documentLength: length) == text.count)
        #expect(system.metricsStore.computationCount == 1)
    }
}

extension DocumentEditorFindNavigationTests {
    @Test(arguments: ["\r\n", "\n"])
    func aMovedSelectionReplacesOnlyItsNewLineAndUndoesTheNextKeystroke(first: String) async throws {
        let second = first == "\n" ? "\r\n" : "\n"
        let original = "x" + first + "y" + second + "z"
        let moved = "y" + first + "x" + second + "z"
        let store = EditorTextSystemStore()
        var text = original
        let editor = EditorView(
            text: Binding(get: { text }, set: { text = $0 }), identity: "line", configuration: .default, store: store
        )
        let (_, window) = Self.mountInWindow(AnyView(editor))
        defer { window.contentView = nil; window.close() }
        let system = try #require(store.existingSystem(for: "line"))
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
        try #require(store.existingSystem(for: "line") === system)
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
        manager.undo()
        #expect(system.text == original)
        #expect(text == original)
        #expect(system.lineIndex == EditorLineIndex(text: original as NSString))
    }
}

private struct MovedSelection {
    let source: String
    let selection: NSRange
    let binding: String
}

/// Run the editor command on the application's default loop. A nested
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
        if let event = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, subtype: 0, data1: 0, data2: 0
        ) {
            NSApp.postEvent(event, atStart: false)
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
