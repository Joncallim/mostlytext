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
    func aMovedSelectionReplacesOnlyItsNewLineAndUndoesTheNextKeystroke(first: String) throws {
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
        try #require(manager.groupsByEvent)
        try #require(manager.groupingLevel == 0)
        // Xcode's app host sometimes keeps an automatic group open even
        // after dispatching the command. Test these two gestures explicitly.
        // EditorLineMoveHistoryTests also requires real automatic closure.
        manager.groupsByEvent = false
        defer { manager.groupsByEvent = true }
        let movedRange = (moved as NSString).range(of: "x" + second)
        try performGesture(in: manager) {
            try #require(system.moveLinesDown())
            #expect(system.text == moved)
            try #require(system.selectedRange == movedRange)
            #expect(text == moved)
        }
        try #require(store.existingSystem(for: "line") === system)
        try #require(system.undoManager === manager)
        try #require(window.firstResponder === view)
        try #require(system.selectedRange == movedRange)
        try #require(text == moved && system.text == moved)
        try checkLineHistory(in: system, first: first, second: second, binding: { text })
    }

    private func checkLineHistory(
        in system: EditorTextSystem,
        first: String,
        second: String,
        binding: () -> String
    ) throws {
        let manager = system.undoManager
        let view = system.textView
        let original = "x" + first + "y" + second + "z"
        let moved = "y" + first + "x" + second + "z"
        let movedRange = (moved as NSString).range(of: "x" + second)
        func type(_ letter: String) throws {
            try performGesture(in: manager) {
                view.insertText(letter, replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }
        func check(_ value: String, selection: NSRange? = nil) {
            #expect(system.text.utf8.elementsEqual(value.utf8))
            #expect(binding().utf8.elementsEqual(value.utf8))
            #expect(system.lineIndex == EditorLineIndex(text: value as NSString))
            if let selection {
                #expect(system.selectedRange == selection)
            }
        }
        try type("R")
        let typed = "y" + first + "Rz"
        check(typed)
        let originalRange = (original as NSString).range(of: "x" + first)
        for _ in 0 ..< 2 {
            manager.undo()
            check(moved, selection: movedRange)
            manager.undo()
            check(original, selection: originalRange)
            #expect(!manager.canUndo)
            manager.redo()
            check(moved, selection: movedRange)
            manager.redo()
            check(typed)
            #expect(!manager.canRedo)
        }
        manager.undo()
        manager.undo()
        try type("Q")
        check("Qy" + second + "z")
        #expect(!manager.canRedo)
    }

    private func performGesture(in manager: UndoManager, _ body: () throws -> Void) throws {
        try #require(manager.groupingLevel == 0)
        manager.beginUndoGrouping()
        defer { manager.endUndoGrouping() }
        try body()
    }
}
