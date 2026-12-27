import AppKit
@testable import EditorCore
import FileCore
import Testing
import TextSearch

@MainActor
@Suite("Retained Find selection during line-ending changes")
struct EditorFindLineEndingTests {
    @Test(arguments: [LineEnding.lineFeed, .crlf, .carriageReturn])
    func conversionPreservesOnlyTheChosenMatches(_ target: LineEnding) async throws {
        let source = "😀\r\ncat\rcat\ncat\r\ncat\nz"
        let system = EditingAssistIntegrationSupport.makeSystem(text: source)
        let window = EditingAssistIntegrationSupport.mountInWindow(system)
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        defer {
            window.orderOut(nil)
            withExtendedLifetime(coordinator) {}
        }
        let domain = (source as NSString).range(of: "cat\ncat")
        let model = EditorFindModel(query: "cat", options: SearchOptions(searchesSelectionOnly: true))
        #expect(await model.updateMatches(in: source, selection: domain))
        #expect(model.matches.count == 2)
        var changes = [EditorTextChange]()
        system.textChangeObserver = { change in
            changes.append(change)
            model.noteTextChange(change)
        }

        try #require(system.convertLineEndings(to: target))
        let expected = ["😀", "cat", "cat", "cat", "cat", "z"].joined(separator: target.text)
        #expect(Array(system.text.utf16) == Array(expected.utf16))
        #expect(changes.count == 1)
        #expect(system.pendingLineEndingEdit == nil)
        let start = ("😀" + target.text + "cat" + target.text).utf16.count
        let distance = 3 + target.text.utf16.count
        #expect(model.searchDomain == NSRange(location: start, length: 3 + distance))
        #expect(await model.updateMatches(in: system.text))
        #expect(model.matches.map(\.range.location) == [start, start + distance])
        system.undoManager.undo()
        #expect(Array(system.text.utf16) == Array(source.utf16))
        #expect(model.searchDomainLost)
        system.undoManager.redo()
        #expect(Array(system.text.utf16) == Array(expected.utf16))
        #expect(model.searchDomainLost)
        #expect(await model.updateMatches(in: system.text))
        #expect(model.matches.isEmpty)
    }

    @Test func replacingTheSameSpanWithoutAConversionLosesScope() async throws {
        let source = "a\r\nfoo\r\nfoo\r\nb"
        let system = EditingAssistIntegrationSupport.makeSystem(text: source)
        let window = EditingAssistIntegrationSupport.mountInWindow(system)
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        defer {
            window.orderOut(nil)
            withExtendedLifetime(coordinator) {}
        }
        let model = EditorFindModel(query: "foo", options: SearchOptions(searchesSelectionOnly: true))
        #expect(await model.updateMatches(in: source, selection: NSRange(location: 3, length: 8)))
        system.textChangeObserver = { model.noteTextChange($0) }
        // After undo the same geometry and bytes now come from a normal
        // insertion. The earlier conversion must leave no authority behind.
        try #require(system.convertLineEndings(to: .lineFeed))
        system.undoManager.undo()
        try #require(system.text == source)
        try #require(await model.updateMatches(in: source, selection: NSRange(location: 3, length: 8)))
        try #require(model.matches.count == 2)
        system.textView.insertText("\nfoo\nfoo\n", replacementRange: NSRange(location: 1, length: 12))
        #expect(system.text == "a\nfoo\nfoo\nb")
        #expect(model.searchDomainLost)
        #expect(await model.updateMatches(in: system.text))
        #expect(model.matches.isEmpty)
    }

    @Test(arguments: [true, false])
    func aPendingSearchCannotPublishAcrossEqualLengthConversion(scoped: Bool) async throws {
        let source = "a\ncat\ncat\nb"
        let system = EditingAssistIntegrationSupport.makeSystem(text: source)
        let window = EditingAssistIntegrationSupport.mountInWindow(system)
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        defer {
            window.orderOut(nil)
            withExtendedLifetime(coordinator) {}
        }
        let model = EditorFindModel(query: "cat", options: SearchOptions(searchesSelectionOnly: scoped))
        system.textChangeObserver = { model.noteTextChange($0) }
        let scope = NSRange(location: 2, length: 3)
        let pending = model.beginSearch(in: source, selection: scope)
        try #require(system.convertLineEndings(to: .carriageReturn))
        #expect(await !pending.value)
        #expect(model.matches.isEmpty)
        #expect(model.searchDomain == (scoped ? scope : nil))
        #expect(await model.updateMatches(in: system.text))
        #expect(model.matches.map(\.range.location) == (scoped ? [2] : [2, 6]))
    }

    @Test func cancellingProvisionalTextKeepsThePendingDocumentSearch() async throws {
        let source = "cat cat"
        let system = EditingAssistIntegrationSupport.makeSystem(text: source)
        let window = EditingAssistIntegrationSupport.mountInWindow(system)
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        defer {
            window.orderOut(nil)
            withExtendedLifetime(coordinator) {}
        }
        system.selectedRange = NSRange(location: 3, length: 0)
        let model = EditorFindModel(query: "cat")
        var changed = false
        system.textChangeObserver = {
            changed = true
            model.noteTextChange($0)
        }
        let unset = NSRange(location: NSNotFound, length: 0)
        let pending = model.beginSearch(in: source)
        system.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: unset)
        try #require(system.textView.hasMarkedText())
        system.textView.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: unset)
        system.textView.unmarkText()
        try #require(!system.textView.hasMarkedText())
        try #require(changed)
        try #require(system.text == source)
        #expect(await pending.value)
        #expect(model.matches.map(\.range.location) == [0, 4])
    }

    @Test func endpointsAreMappedInUTF16AndUnsafeRangesAreRejected() throws {
        let source = "é\r\n😀\n\r\n" as NSString
        let selection = EditorSelectionSet(single: NSRange(location: 0, length: 0))
        let conversion = try #require(EditorTextTransforms.lineEndingConversion(
            text: source, selection: selection, target: .lineFeed
        ))
        let mapping = conversion.mapping
        // Interior CRLF positions follow the one-unit replacement.
        let offsets = [0, 1, 2, 2, 3, 4, 5, 6, 6]
        for (start, mapped) in offsets.enumerated() {
            for end in start ..< offsets.count {
                let range = NSRange(location: start, length: end - start)
                #expect(mapping.remap(range) == NSRange(location: mapped, length: offsets[end] - mapped))
            }
        }
        #expect(mapping.remap(NSRange(location: NSNotFound, length: 1)) == nil)
        #expect(mapping.remap(NSRange(location: 1, length: Int.max)) == nil)
        #expect(mapping.remap(NSRange(location: source.length, length: 1)) == nil)
    }
}
