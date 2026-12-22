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
        system.textView.insertText("\nfoo\nfoo\n", replacementRange: NSRange(location: 1, length: 12))
        #expect(system.text == "a\nfoo\nfoo\nb")
        #expect(model.searchDomainLost)
        #expect(await model.updateMatches(in: system.text))
        #expect(model.matches.isEmpty)
    }
}
