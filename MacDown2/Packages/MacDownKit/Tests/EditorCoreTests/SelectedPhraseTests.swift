@testable import EditorCore
import Foundation
import Testing
import TextSearch

@MainActor
struct SelectedPhraseTests {
    private let words = "cat cat cat"

    @Test(arguments: [false, true])
    func earlierOverlappingOccurrencesDoNotConsumeTheSelectedPhrase(regex: Bool) async {
        let options = SearchOptions(isRegex: regex, searchesSelectionOnly: true)
        for (text, phrase, start) in [
            (words, "cat cat", 4),
            ("cat\r\ncat\r\ncat\r\ncat\r\ncat", "cat\r\ncat", 5),
            ("🙂🙂🙂", "🙂🙂", 2),
            ("e\u{301}e\u{301}e\u{301}", "e\u{301}e\u{301}", 2),
        ] {
            let range = NSRange(location: start, length: phrase.utf16.count)
            let model = EditorFindModel(query: phrase, options: options)
            await model.updateMatches(in: text, selection: range, preferringLocationNear: start)
            #expect(model.matches.map(\.range) == [range])
            #expect(model.currentMatch?.range == range)
            #expect(model.replaceAllTransaction(with: "x")?.replacements.map(\.range) == [range])
        }
    }

    @Test func theExplicitLiteralSelectionOwnsTheAmbiguousOccurrence() async {
        let model = EditorFindModel(query: "cat cat")
        let chosen = NSRange(location: 12, length: 7)
        let source = "cat cat cat cat cat cat cat"
        let expected = [0, 12, 20].map { NSRange(location: $0, length: 7) }
        model.isActive = true
        await model.updateMatches(in: source, selection: chosen, preferringLocationNear: chosen.location)
        #expect(model.matches.map(\.range) == expected)
        #expect(model.currentMatch?.range == chosen)
        #expect(model.replaceCurrentTransaction(with: "x")?.replacements.map(\.range) == [chosen])
        #expect(model.selectionSetForAllMatches?.ranges == expected)
        model.suspendView(in: source)
        model.reconcileRemount(in: source)
        await model.updateMatches(in: source, preferringLocationNear: chosen.location)
        #expect(model.matches.map(\.range) == expected)
        model.isActive = false
        model.isActive = true
        await model.updateMatches(in: source, preferringLocationNear: 12)
        #expect(model.matches.map(\.range.location) == [0, 8, 16])
    }

    @Test func genuineContextSurvivesTheSelectedRange() async {
        let options = SearchOptions(isRegex: true, searchesSelectionOnly: true)
        let model = EditorFindModel(options: options)
        let body = "p cat cat z"
        let selection = NSRange(location: 2, length: 7)
        for pattern in ["^cat", "cat$", "cat z", "cat.*"] {
            model.query = pattern
            await model.updateMatches(in: body, selection: selection)
            #expect(model.matches.isEmpty)
        }
        model.query = "(?<=p )cat cat(?= z)"
        await model.updateMatches(in: body, selection: selection)
        #expect(model.currentMatch?.range == selection)
        model.query = "\\n"
        await model.updateMatches(in: "x\r\ncat", selection: NSRange(location: 2, length: 4))
        #expect(model.matches.isEmpty)
        await model.updateMatches(in: "x\r\ncat", selection: NSRange(location: 1, length: 4))
        #expect(model.currentMatch?.range == NSRange(location: 1, length: 2))
    }

    @Test func wholeWordsAndFolderOrderRemainUnchanged() async throws {
        let opts = SearchOptions(isWholeWord: true, searchesSelectionOnly: true)
        let model = EditorFindModel(query: "cat", options: opts)
        await model.updateMatches(in: "precat catbox", selection: NSRange(location: 3, length: 7))
        #expect(model.matches.isEmpty)
        let full = try TextSearchEngine.matches(in: words, query: "cat cat", options: opts)
        #expect(full.map(\.range) == [NSRange(location: 0, length: 7)])
    }
}
