import EditorCore
import FileCore
import Foundation
import JSONSupport
@testable import MacDown2
import SwiftUI
import Testing

@MainActor
struct JSONFormattingCommandTests {
    @MainActor
    private final class Selection {
        var current: JSONFormattingCommand.Target?

        init(_ text: String) {
            current = Self.makeTarget(text)
        }

        static func makeTarget(_ text: String) -> JSONFormattingCommand.Target {
            let document = FileDocument(text: text)
            return (document, EditorTextSystem(identity: UUID().uuidString, initialText: text, configuration: .default))
        }
    }

    @Test(arguments: [false, true])
    func cannotTransferACommandToAnotherTab(waitForFormatter: Bool) async throws {
        let text = #"{"a":1}"#
        let selection = Selection(text)
        let first = try #require(selection.current)
        let other = Selection.makeTarget(text)
        #expect(first.editor.contentRevision == other.editor.contentRevision)
        #expect(first.document.mutationGeneration == other.document.mutationGeneration)
        let gate = FolderSearchGate()
        let started = JSONFormattingCommand.start(sortKeys: false, format: { baseline in
            await gate.wait()
            return JSONFormatter.format(baseline.text, options: baseline.options)
        }, current: { selection.current })
        let task = try #require(started)
        if waitForFormatter {
            #expect(await FolderSearchGate.waitForEntry(gate.entered))
        }
        selection.current = other
        gate.release()
        #expect(await task.value == false)
        #expect(first.editor.text == text)
        #expect(other.editor.text == text)
    }

    @Test func refusesAModelMismatchAndAppliesAnExactSort() async throws {
        let original = "{\n  \"\u{E9}\": 1,\n  \"e\u{301}\": 1\n}\n"
        let sorted = "{\n  \"e\u{301}\": 1,\n  \"\u{E9}\": 1\n}\n"
        let selection = Selection(original)
        let matching = try #require(selection.current)
        selection.current?.document.text = sorted
        let refused = JSONFormattingCommand.start(sortKeys: true) { selection.current }
        #expect(refused == nil)
        selection.current = matching
        let started = JSONFormattingCommand.start(sortKeys: true) { selection.current }
        let task = try #require(started)
        #expect(await task.value)
        #expect(matching.editor.text.utf8.elementsEqual(sorted.utf8))
    }
}

extension JSONFormattingCommandTests {
    @Test(arguments: [false, true])
    func formattingKeepsThePrimaryOfTwoDisjointSelections(_ mounted: Bool) async throws {
        let original = #"["cat","cat"]"#
        let selection = Selection(original)
        let store = EditorTextSystemStore()
        let identity = UUID().uuidString
        let attachment = mounted ? DocumentEditorFindNavigationTests.mountInWindow(AnyView(EditorView(
            text: .constant(original), identity: identity, configuration: .default, store: store
        ))) : nil
        defer { attachment?.1.contentView = nil; attachment?.1.close() }
        if mounted {
            selection.current?.editor = try #require(store.existingSystem(for: identity))
        }
        let editor = try #require(selection.current?.editor)
        let top = NSRange(location: 2, length: 3)
        let primary = NSRange(location: 8, length: 3)
        editor.selectionSet = EditorSelectionSet(ranges: [top, primary], primaryIndex: 1)
        try #require(editor.textView.selectedRanges.count == 2)
        try #require(editor.selectedRange == top && editor.selectionSet.primaryRange == primary)
        let started = JSONFormattingCommand.start(sortKeys: false) { selection.current }
        let task = try #require(started)
        try #require(await task.value)
        #expect(editor.selectionSet == EditorSelectionSet(single: primary))
        #expect(editor.text.isExactlyEqual(to: "[\n  \"cat\",\n  \"cat\"\n]\n"))
        #expect(editor.textView.selectedRanges.map(\.rangeValue) == [primary])
        editor.undoManager.undo()
        #expect(editor.text.isExactlyEqual(to: original))
    }
}
