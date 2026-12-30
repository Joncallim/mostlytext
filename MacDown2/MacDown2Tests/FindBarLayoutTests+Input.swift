import AppKit
import ApplicationServices
import EditorCore
import FileCore
@testable import MacDown2
import SwiftUI
import Testing
import Workspace

extension FindBarLayoutTests {
    @MainActor
    private struct FindFixture {
        let coordinator: WindowCoordinator
        let window: NSWindow
        let editor: EditorTextSystem
        let find: EditorFindModel

        func close() {
            window.contentView = nil
            window.close()
        }
    }

    private func mountFind(_ source: String) throws -> FindFixture {
        typealias Harness = DocumentEditorFindNavigationTests
        let coordinator = Harness.makeCoordinator()
        let model = coordinator.makeWindowModel()
        model.tabStore.newTab(document: FileDocument(text: source, recoveryBuffer: coordinator.recoveryBuffer))
        let tab = try #require(model.tabStore.activeTab)
        let id = tab.id.uuidString
        let systems = EditorTextSystemStore()
        let searches = EditorFindModelStore()
        let find = searches.model(for: id)
        find.query = "absent"
        let split = Harness.makeSplit(
            model: model, tab: tab, text: source, editorStore: systems, findStore: searches
        )
        let (_, window) = Harness.mountInWindow(AnyView(split.environment(\.windowCoordinator, coordinator)))
        let editor = try #require(systems.existingSystem(for: id))
        try #require(window.makeFirstResponder(editor.textView))
        return FindFixture(coordinator: coordinator, window: window, editor: editor, find: find)
    }

    @Test(arguments: [false, true])
    func openingFindRetainsTheSelectedOverlappingRows(scoped: Bool) async throws {
        let source = "cat\r\ncat\r\ncat\r\ncat\r\ncat"
        let test = try mountFind(source)
        defer { test.close() }
        let range = NSRange(location: 5, length: 8)
        test.editor.selectedRange = range
        test.find.options.searchesSelectionOnly = scoped
        test.coordinator.toggleFind(test.find, in: test.editor)
        let limit = ContinuousClock.now.advanced(by: .seconds(3))
        while test.find.isSearching || !test.find.matchesAreCurrent(forLiveText: source),
              ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(test.find.matchesAreCurrent(forLiveText: source))
        #expect(test.find.query.utf8.elementsEqual("cat\r\ncat".utf8))
        #expect(test.find.currentMatch?.range == range)
        #expect(test.find.replaceCurrentTransaction(with: "x")?.replacements.map(\.range) == [range])
        #expect(test.editor.selectionSet.primaryRange == range)
        #expect(test.editor.text.utf8.elementsEqual(source.utf8))
    }

    @Test(arguments: [false, true])
    func reopeningFindPrefersANewPrimarySelection(_ multiple: Bool) async throws {
        let source = "cat xxx cat"
        let test = try mountFind(source)
        defer { test.close() }
        let find = test.find
        let editor = test.editor
        let first = NSRange(location: 0, length: 3)
        let second = NSRange(location: 8, length: 3)
        editor.selectedRange = first
        test.coordinator.toggleFind(find, in: editor)
        try await waitForHits(find)
        try #require(find.currentMatch?.range == first)
        test.coordinator.toggleFind(find, in: editor)
        try #require(!find.isActive && find.dismissedAnchor == first.location)
        test.window.contentView?.layoutSubtreeIfNeeded()
        await Task.yield()
        editor.selectionSet = multiple
            ? EditorSelectionSet(ranges: [first, second], primaryIndex: 1)
            : EditorSelectionSet(single: second)
        try #require(editor.selectionSet.primaryRange == second)
        test.coordinator.toggleFind(find, in: editor)
        try await waitForHits(find)
        #expect(find.currentMatch?.range == second)
        #expect(editor.selectionSet.primaryRange == second)
        let transaction = try #require(find.replaceCurrentTransaction(with: "dog"))
        #expect(transaction.replacements.map(\.range) == [second])
        let limit = ContinuousClock.now.advanced(by: .seconds(3))
        while editor.textView.selectedRanges.map(\.rangeValue) != [second], ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(editor.textView.selectedRanges.map(\.rangeValue) == [second])
        test.coordinator.toggleFind(find, in: editor)
        try #require(!find.isActive && test.window.firstResponder === editor.textView)
        #expect(editor.selectionSet == EditorSelectionSet(single: second))
        editor.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.text.utf8.elementsEqual("cat xxx x".utf8))
        try #require(editor.undoManager.canUndo)
        editor.undoManager.undo()
        #expect(editor.text.utf8.elementsEqual(source.utf8))
    }

    private func waitForHits(_ find: EditorFindModel) async throws {
        let limit = ContinuousClock.now.advanced(by: .seconds(3))
        while find.currentMatch == nil, ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(find.matches.count == 2 && !find.isSearching)
    }

    @Test func immediateQueryInputCannotReplaceTheDocument() async throws {
        let source = "One zebra.\r\nTwo 🦓."
        let test = try mountFind(source)
        defer { test.close() }
        let editor = test.editor
        let window = test.window
        let find = test.find
        editor.selectedRange = NSRange(location: 0, length: source.utf16.count)
        test.coordinator.toggleFind(find, in: editor)
        try #require(find.isActive)
        // Dispatch to the actual first responder before yielding to another task.
        // A delayed focus request can otherwise pass while the document is still editable.
        let initial = window.firstResponder
        let typing = try #require(initial as? NSTextView)
        typing.selectAll(nil)
        typing.insertText("zebra", replacementRange: typing.selectedRange())
        #expect(editor.text.utf8.elementsEqual(source.utf8))
        #expect(initial !== editor.textView)
        window.contentView?.layoutSubtreeIfNeeded()
        for _ in 0 ..< 50 where find.query != "zebra" {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(find.query == "zebra")
        #expect(editor.text.utf8.elementsEqual(source.utf8))
    }

    @Test(arguments: [true, false])
    func dismissingFindReturnsKeyboardControlToItsSource(_ escape: Bool) async throws {
        let source = "alpha route beta"
        let test = try mountFind(source)
        defer { test.close() }
        let range = (source as NSString).range(of: "route")
        test.editor.selectedRange = range
        test.coordinator.toggleFind(test.find, in: test.editor)
        let input = try #require(test.window.firstResponder as? NSTextView)
        try #require(input !== test.editor.textView)
        if escape {
            input.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        } else {
            test.coordinator.toggleFind(test.find, in: test.editor)
        }
        try #require(!test.find.isActive)
        #expect(test.window.firstResponder === test.editor.textView)
        test.window.contentView?.layoutSubtreeIfNeeded()
        await Task.yield()
        #expect(test.window.firstResponder === test.editor.textView)
        #expect(test.editor.selectedRange == range)
        let destination = try #require(test.window.firstResponder as? NSTextView)
        destination.moveLeft(nil)
        #expect(test.editor.selectedRange == NSRange(location: range.location, length: 0))
        #expect(test.editor.text.utf8.elementsEqual(source.utf8))
    }

    @Test func hidingFindLeavesUnrelatedInputAlone() throws {
        let test = try mountFind("alpha")
        defer { test.close() }
        test.coordinator.toggleFind(test.find, in: test.editor)
        try #require(test.find.isActive)
        let other = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 28))
        test.window.contentView?.addSubview(other)
        try #require(test.window.makeFirstResponder(other))
        let input = try #require(other.currentEditor())
        test.coordinator.toggleFind(test.find, in: test.editor)
        #expect(!test.find.isActive)
        #expect(test.window.firstResponder === input)
    }

    @Test func aDetachedSourceCannotArmFindForTheNextMount() throws {
        let test = try mountFind("absent zebra")
        defer { test.close() }
        test.window.contentView = nil
        try #require(test.editor.textView.window == nil)
        let token = test.coordinator.folderSearchNavigationDidChange()
        test.coordinator.toggleFind(test.find, in: test.editor)
        #expect(test.coordinator.folderSearchNavigationIsCurrent(token))
        #expect(!test.find.isActive)
        #expect(test.find.pendingRevealNavigationToken == nil)
    }

    @Test func activeFieldCompositionSurvivesFindToggle() throws {
        let test = try mountFind("intact")
        defer { test.close() }
        let other = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        test.window.contentView?.addSubview(other)
        try #require(test.window.makeFirstResponder(other))
        let input = try #require(other.currentEditor() as? NSTextView)
        input.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0),
                            replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(input.hasMarkedText())
        test.coordinator.toggleFind(test.find, in: test.editor)
        #expect(!test.find.isActive)
        #expect(other.currentEditor() === input)
        #expect(input.hasMarkedText())
        #expect(test.editor.text == "intact")
    }

    @Test func composingInFindProtectsTheFieldUntilCommit() async throws {
        let test = try mountFind("absent 日本")
        defer { test.close() }
        test.coordinator.toggleFind(test.find, in: test.editor)
        let input = try #require(test.window.firstResponder as? NSTextView)
        try #require(input !== test.editor.textView)
        input.selectAll(nil)
        input.setMarkedText("日本", selectedRange: NSRange(location: 2, length: 0),
                            replacementRange: input.selectedRange())
        try #require(input.hasMarkedText())
        test.coordinator.toggleFind(test.find, in: test.editor)
        try #require(test.find.isActive)
        try #require(input.hasMarkedText())
        input.unmarkText()
        for _ in 0 ..< 50 where test.find.query != "日本" || test.find.isSearching {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(test.find.query == "日本")
        #expect(test.editor.text == "absent 日本")
        test.coordinator.toggleFind(test.find, in: test.editor)
        #expect(!test.find.isActive)
    }

    @Test func aSelectionSeedsTheQueryOnlyWhenOpeningFind() throws {
        let token = "e\u{301} 🦓\r\n葉"
        let source = "prefix " + token + " suffix"
        let test = try mountFind(source)
        defer { test.close() }
        test.editor.selectedRange = (source as NSString).range(of: token)
        test.coordinator.toggleFind(test.find, in: test.editor)
        let input = try #require(test.window.firstResponder as? NSTextView)
        try #require(input !== test.editor.textView)
        #expect(test.find.query.utf8.elementsEqual(token.utf8))
        #expect(input.string.utf8.elementsEqual(token.utf8))
        #expect(input.selectedRange() == NSRange(location: 0, length: token.utf16.count))
        test.coordinator.toggleFind(test.find, in: test.editor)
        test.window.contentView?.layoutSubtreeIfNeeded()
        test.editor.selectedRange = NSRange(location: 0, length: 0)
        test.find.query = "prior"
        test.coordinator.toggleFind(test.find, in: test.editor)
        #expect(test.find.query == "prior")
        #expect(test.editor.text.utf8.elementsEqual(source.utf8))
    }

    @Test func aCommittedQueryReplacesMarkedTextWithoutASecondEdit() async throws {
        let test = try mountFind("absent 日本")
        defer { test.close() }
        test.coordinator.toggleFind(test.find, in: test.editor)
        let input = try #require(test.window.firstResponder as? NSTextView)
        try #require(input !== test.editor.textView)
        input.selectAll(nil)
        input.setMarkedText("日本", selectedRange: NSRange(location: 2, length: 0),
                            replacementRange: input.selectedRange())
        try #require(input.hasMarkedText())
        input.unmarkText()
        try #require(!input.hasMarkedText())
        for _ in 0 ..< 80 where test.find.query != "日本" || test.find.isSearching {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(test.find.query == "日本")
        #expect(test.editor.text == "absent 日本")
    }

    @Test(arguments: [false, true])
    func explicitSelectionOutlivesCaretMovement(_ multiple: Bool) throws {
        let token = "e\u{301} 🦓\r\n葉"
        let source = "cat " + token + " suffix"
        let test = try mountFind(source)
        defer { test.close() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let phrase = (source as NSString).range(of: token)
        let selection = multiple
            ? EditorSelectionSet(ranges: [NSRange(location: 0, length: 3), phrase], primaryIndex: 1)
            : EditorSelectionSet(single: phrase)
        test.editor.selectionSet = selection
        let before = test.editor.textView.undoManager?.canUndo
        test.coordinator.useSelectionForFind(test.find, in: test.editor, pasteboard: board)
        let shared = try #require(board.string(forType: .string))
        #expect(shared.utf8.elementsEqual(token.utf8))
        #expect(test.find.query.utf8.elementsEqual(token.utf8))
        #expect(!test.find.isActive)
        #expect(test.window.firstResponder === test.editor.textView)
        #expect(test.editor.selectionSet == selection)
        #expect(test.editor.textView.undoManager?.canUndo == before)

        test.editor.selectedRange = NSRange(location: NSMaxRange(phrase), length: 0)
        let version = board.changeCount
        test.coordinator.useSelectionForFind(test.find, in: test.editor, pasteboard: board)
        #expect(board.changeCount == version)
        test.coordinator.toggleFind(test.find, in: test.editor)
        let input = try #require(test.window.firstResponder as? NSTextView)
        #expect(input !== test.editor.textView)
        #expect(input.string.utf8.elementsEqual(token.utf8))
        #expect(test.editor.text.utf8.elementsEqual(source.utf8))
    }

    @Test func selectionForFindDoesNotPublishFromAnUnfocusedOrComposingEditor() throws {
        let test = try mountFind("cat on a mat")
        defer { test.close() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let version = board.changeCount
        test.editor.selectedRange = NSRange(location: 0, length: 3)
        let other = NSTextField(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        test.window.contentView?.addSubview(other)
        try #require(test.window.makeFirstResponder(other))
        test.coordinator.useSelectionForFind(test.find, in: test.editor, pasteboard: board)
        #expect(test.find.query == "absent")
        #expect(board.changeCount == version)
        let view = test.editor.textView
        try #require(test.window.makeFirstResponder(view))
        view.setMarkedText("に", selectedRange: NSRange(location: 0, length: 1),
                           replacementRange: NSRange(location: 0, length: 3))
        try #require(view.hasMarkedText() && view.selectedRange().length == 1)
        test.coordinator.useSelectionForFind(test.find, in: test.editor, pasteboard: board)
        #expect(view.hasMarkedText())
        #expect(test.find.query == "absent")
        #expect(board.changeCount == version)
    }

    @Test func usingSelectionWithFindOpenNeverMovesTheNextEdit() async throws {
        let source = "cat xxx cat"
        let test = try mountFind(source)
        defer { test.close() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let editor = test.editor
        let find = test.find
        test.coordinator.toggleFind(find, in: editor)
        try #require(find.isActive && test.window.makeFirstResponder(editor.textView))
        let first = NSRange(location: 0, length: 3)
        let last = NSRange(location: 8, length: 3)
        let primary = EditorSelectionSet(single: last)
        for selection in [primary, EditorSelectionSet(ranges: [first, last], primaryIndex: 0), primary] {
            editor.selectionSet = selection
            let prior = find.searchGeneration
            test.coordinator.useSelectionForFind(find, in: editor, pasteboard: board)
            let limit = ContinuousClock.now.advanced(by: .seconds(3))
            while find.searchGeneration == prior || find.isSearching || !find.matchesAreCurrent(forLiveText: source),
                  ContinuousClock.now < limit {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(find.searchGeneration != prior && find.matchesAreCurrent(forLiveText: source))
            #expect(find.currentMatch?.range == selection.primaryRange)
            #expect(test.window.firstResponder === editor.textView)
            try #require(editor.selectionSet == selection)
        }
        editor.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.text.utf8.elementsEqual("cat xxx x".utf8))
        editor.undoManager.undo()
        #expect(editor.text.utf8.elementsEqual(source.utf8))
    }

    @Test(arguments: [false, true])
    func usingSelectedRowsPreservesOverlapsOrAnExistingScope(scoped: Bool) async throws {
        let source = "cat\r\ncat\r\ncat\r\ncat"
        let test = try mountFind(source)
        defer { test.close() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let domain = NSRange(location: 5, length: 13)
        let target = NSRange(location: scoped ? 10 : 5, length: 8)
        let find = test.find
        if scoped {
            test.editor.selectedRange = domain
        }
        find.options.searchesSelectionOnly = scoped
        test.coordinator.toggleFind(find, in: test.editor)
        let limit = ContinuousClock.now.advanced(by: .seconds(3))
        while !find.matchesAreCurrent(forLiveText: source), ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(find.matchesAreCurrent(forLiveText: source) && test.window
            .makeFirstResponder(test.editor.textView))
        test.editor.selectedRange = target
        test.coordinator.useSelectionForFind(find, in: test.editor, pasteboard: board)
        while !find.matchesAreCurrent(forLiveText: source), ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(find.matchesAreCurrent(forLiveText: source))
        #expect(find.currentMatch?.range == target)
        #expect(test.editor.selectedRange == target)
        #expect(find.replaceCurrentTransaction(with: "dog")?.replacements.map(\.range) == [target])
        if scoped {
            #expect(find.matchCount == 1 && find.searchDomain == domain)
        }
    }
}
