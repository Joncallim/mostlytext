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

    @Test func ambiguousCountsDoNotLeakIntoLaterSearches() async {
        let model = EditorFindModel(query: "aa")
        let middle = NSRange(location: 1, length: 2)
        await model.updateMatches(in: "aaaa", selection: middle, preferringLocationNear: 1)
        #expect(model.matches.map(\.range) == [middle])
        #expect(model.replaceAllTransaction(with: "R")?.replacements.map(\.range) == [middle])
        await model.updateMatches(in: "aaaaX", preferringLocationNear: 1)
        #expect(model.matches.map(\.range.location) == [0, 2])
        await model.updateMatches(in: "aaaa", preferringLocationNear: 1)
        #expect(model.matches.map(\.range.location) == [0, 2])
        await model.updateMatches(in: "aaaa", selection: middle, preferringLocationNear: 0)
        #expect(model.matches.map(\.range.location) == [0, 2])
    }

    @Test func ineligiblePreferredMatchesDoNotSuppressEarlierHits() async {
        let model = EditorFindModel(query: "cat cat", options: SearchOptions(isWholeWord: true))
        let second = NSRange(location: 4, length: 7)
        await model.updateMatches(in: words + "s", selection: second, preferringLocationNear: 4)
        #expect(model.matches.map(\.range.location) == [0])
        model.options.isWholeWord = false
        await model.updateMatches(in: "cat cat cow", selection: second, preferringLocationNear: 4)
        #expect(model.matches.map(\.range.location) == [0])
        model.options.isRegex = true
        await model.updateMatches(in: words, selection: second, preferringLocationNear: 4)
        #expect(model.matches.map(\.range.location) == [0])
    }

    @Test(arguments: [false, true])
    func emptyOrUnusableDomainCannotWidenTheReplacement(regex: Bool) async {
        let options = SearchOptions(isRegex: regex, searchesSelectionOnly: true)
        let model = EditorFindModel(query: "cat", options: options)
        let far = NSRange(location: Int.max, length: Int.max)
        await model.updateMatches(in: words, selection: far)
        #expect(model.matches.isEmpty)
        let last = NSRange(location: 8, length: 3)
        await model.updateMatches(in: words, selection: last)
        #expect(model.matches.map(\.range) == [last])
        model.noteTextChange(.untracked)
        await model.updateMatches(in: words)
        #expect(model.searchDomainLost)
        #expect(model.matches.isEmpty)
        #expect(model.replaceAllTransaction(with: "R") == nil)
    }

    @Test(arguments: ["cat ", "猫咪 ", "𝔸β🙂"])
    func aRejectedWholeWordDoesNotConsumeAnotherStart(unit: String) async {
        let options = SearchOptions(isWholeWord: true, searchesSelectionOnly: true)
        let word = String(unit.prefix(1))
        let body = unit + unit + unit + word
        let phrase = unit + word
        let width = unit.utf16.count
        let chosen = NSRange(location: width, length: body.utf16.count - width)
        let wanted = NSRange(location: 2 * width, length: phrase.utf16.count)
        let model = EditorFindModel(query: phrase, options: options)
        await model.updateMatches(in: body, selection: chosen)
        #expect(model.matches.map(\.range) == [wanted])
        #expect(model.replaceAllTransaction(with: "ok")?.replacements.map(\.range) == [wanted])
    }

    @Test func anExpiredSelectionCannotAuthorizeARegexInsertionAtTheEnd() async {
        let options = SearchOptions(isRegex: true, searchesSelectionOnly: true)
        let model = EditorFindModel(query: "$", options: options)
        await model.updateMatches(in: words, selection: NSRange(location: Int.max, length: 5))
        #expect(model.matches.isEmpty)
        #expect(model.replaceAllTransaction(with: "x") == nil)
    }
}
