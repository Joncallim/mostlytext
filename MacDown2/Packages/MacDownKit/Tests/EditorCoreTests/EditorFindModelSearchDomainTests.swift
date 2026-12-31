@testable import EditorCore
import Foundation
import Testing
import TextSearch

/// #183 F03 — "In Selection" keeps the domain it was established with, through
/// highlight-driven selection changes and through Replace edits.
@MainActor
@Suite("EditorFindModel retained search domain (#183 F03)")
struct EditorFindModelSearchDomainTests {
    private func model(options: SearchOptions = SearchOptions(searchesSelectionOnly: true)) -> EditorFindModel {
        let model = EditorFindModel(query: "cat")
        model.options = options
        return model
    }

    /// What the editor reports for a transaction: one edit per range, highest
    /// location first (each valid in turn).
    private func feed(_ model: EditorFindModel, _ transaction: EditorEditTransaction) {
        for replacement in transaction.replacements.sorted(by: { $0.range.location > $1.range.location }) {
            model.noteTextChange(.edit(
                range: replacement.range,
                replacementLength: (replacement.replacementText as NSString).length
            ))
        }
    }

    private func starts(_ model: EditorFindModel) -> [Int] {
        model.matches.map(\.range.location)
    }

    @Test func theDomainSurvivesRefreshesThatCarryNoSelection() async {
        let model = model()
        let text = "cat cat cat"
        await model.updateMatches(in: text, selection: NSRange(location: 0, length: 7), preferringLocationNear: 0)
        #expect(starts(model) == [0, 4])

        // The editor's live selection is now the highlighted match / a caret;
        // refreshes pass no selection and must not narrow or widen the domain.
        await model.updateMatches(in: text, preferringLocationNear: 4)
        #expect(starts(model) == [0, 4])
        #expect(model.searchDomain == NSRange(location: 0, length: 7))
    }

    @Test func replacingInsideTheDomainDoesNotAdmitMatchesOutsideIt() async throws {
        let model = model()
        var text = "cat cat cat"
        await model.updateMatches(in: text, selection: NSRange(location: 0, length: 7), preferringLocationNear: 0)
        let transaction = try #require(model.replaceCurrentTransaction(with: "dog"))
        feed(model, transaction)
        text = try #require(LineTransformTestSupport.applied(transaction, to: text)?.text)

        await model.updateMatches(in: text, preferringLocationNear: 4)

        #expect(text == "dog cat cat")
        #expect(starts(model) == [4])
    }

    @Test func aShorterReplacementShrinksTheDomainWithIt() async throws {
        let model = model()
        var text = "cat cat cat"
        await model.updateMatches(in: text, selection: NSRange(location: 0, length: 7), preferringLocationNear: 0)
        let transaction = try #require(model.replaceAllTransaction(with: "x"))
        feed(model, transaction)
        text = try #require(LineTransformTestSupport.applied(transaction, to: text)?.text)

        #expect(text == "x x cat")
        #expect(model.searchDomain == NSRange(location: 0, length: 3))
    }

    @Test func aReplacementBeforeTheDomainShiftsIt() async {
        let model = model()
        let text = "cat xx cat"
        await model.updateMatches(in: text, selection: NSRange(location: 4, length: 6), preferringLocationNear: 0)
        let transaction = EditorEditTransaction(
            replacements: [TextReplacement(range: NSRange(location: 0, length: 3), replacementText: "tiger")],
            undoActionName: "Replace",
            resultingSelection: nil
        )

        feed(model, transaction)

        #expect(model.searchDomain == NSRange(location: 6, length: 6))
    }

    @Test func turningTheOptionOffForgetsTheDomainAndSearchesEverything() async {
        let model = model()
        await model.updateMatches(
            in: "cat cat cat",
            selection: NSRange(location: 0, length: 7),
            preferringLocationNear: 0
        )
        model.options.searchesSelectionOnly = false

        await model.updateMatches(in: "cat cat cat", preferringLocationNear: 0)

        #expect(model.searchDomain == nil)
        #expect(starts(model) == [0, 4, 8])
    }

    @Test func aCaretOnlySelectionFallsBackToTheWholeDocumentAndClearDropsTheDomain() async {
        let model = model()
        await model.updateMatches(
            in: "cat cat cat",
            selection: NSRange(location: 2, length: 0),
            preferringLocationNear: 0
        )
        #expect(starts(model) == [0, 4, 8])
        #expect(model.searchDomain == nil)

        await model.updateMatches(
            in: "cat cat cat",
            selection: NSRange(location: 0, length: 3),
            preferringLocationNear: 0
        )
        model.clearSearchDomain()
        #expect(model.searchDomain == nil)
    }

    // MARK: - Edits of any origin keep the domain in step

    @Test func editsBeforeInsideAndAfterTheDomainAdjustItAsExpected() async {
        let model = model()
        await model.updateMatches(
            in: "0123456789",
            selection: NSRange(location: 4, length: 4),
            preferringLocationNear: 0
        )

        model.noteTextChange(.edit(range: NSRange(location: 0, length: 2), replacementLength: 5)) // before: +3
        #expect(model.searchDomain == NSRange(location: 7, length: 4))

        model.noteTextChange(.edit(range: NSRange(location: 8, length: 1), replacementLength: 3)) // inside: +2
        #expect(model.searchDomain == NSRange(location: 7, length: 6))

        model.noteTextChange(.edit(
            range: NSRange(location: 13, length: 0),
            replacementLength: 9
        )) // at the end: unchanged
        #expect(model.searchDomain == NSRange(location: 7, length: 6))

        model.noteTextChange(.edit(range: NSRange(location: 20, length: 1), replacementLength: 0)) // after: unchanged
        #expect(model.searchDomain == NSRange(location: 7, length: 6))
    }

    @Test func anEditStraddlingABoundaryCoversTheNewText() async {
        let model = model()
        await model.updateMatches(
            in: "0123456789",
            selection: NSRange(location: 4, length: 4),
            preferringLocationNear: 0
        )

        model.noteTextChange(.edit(range: NSRange(location: 2, length: 4), replacementLength: 1)) // straddles the start
        #expect(model.searchDomain == NSRange(location: 2, length: 3))
    }

    @Test func aChangeWithoutGeometryLosesTheScopeAndMatchesNothingUntilItIsReestablished() async {
        let model = model()
        let text = "cat cat cat"
        await model.updateMatches(in: text, selection: NSRange(location: 0, length: 7), preferringLocationNear: 0)
        #expect(starts(model) == [0, 4])

        model.noteTextChange(.untracked)
        await model.updateMatches(in: text, preferringLocationNear: 0)
        #expect(model.searchDomainLost)
        #expect(starts(model).isEmpty)

        await model.updateMatches(in: text, selection: NSRange(location: 4, length: 7), preferringLocationNear: 0)
        #expect(!model.searchDomainLost)
        #expect(starts(model) == [4, 8])
    }

    @Test func anUntrackedEqualTextChangeImmediatelyRevokesOldSelectionMatches() async {
        let model = model()
        let text = "cat cat cat"
        await model.updateMatches(in: text, selection: NSRange(location: 0, length: 7))
        #expect(model.matchesAreCurrent(forLiveText: text))
        #expect(model.replaceCurrentTransaction(with: "dog") != nil)

        // Undo/reload can report an untracked change before the asynchronous
        // Find refresh runs. Equal live bytes alone cannot authorise Replace.
        model.noteTextChange(.untracked)
        #expect(model.searchDomainLost)
        #expect(!model.matchesAreCurrent(forLiveText: text))

        await model.updateMatches(in: text)
        #expect(!model.matchesAreCurrent(forLiveText: text))
        #expect(model.matches.isEmpty)
        await model.updateMatches(in: text, selection: NSRange(location: 4, length: 7))
        #expect(model.matchesAreCurrent(forLiveText: text))
        #expect(starts(model) == [4, 8])
    }

    @Test func aRemappedDomainRejectsOldMatchesBeforeRecomputeButAnUnchangedDomainDoesNot() async {
        let model = model()
        let text = "cat cat cat tail"
        await model.updateMatches(in: text, selection: NSRange(location: 4, length: 7))
        #expect(model.matchesAreCurrent(forLiveText: text))

        model.noteTextChange(.edit(range: NSRange(location: 12, length: 1), replacementLength: 1))
        #expect(model.matchesAreCurrent(forLiveText: text), "an edit after the retained domain does not move it")

        // The retained range moves before the off-main matcher can recompute.
        // Holding the bytes equal isolates scope identity from text identity.
        model.noteTextChange(.edit(range: NSRange(location: 0, length: 0), replacementLength: 1))
        #expect(model.searchDomain == NSRange(location: 5, length: 7))
        #expect(!model.matchesAreCurrent(forLiveText: text))
        await model.updateMatches(in: text)
        #expect(model.matchesAreCurrent(forLiveText: text))
    }

    @Test func changesAreIgnoredWhileInSelectionIsOff() async {
        let model = model(options: SearchOptions())
        await model.updateMatches(in: "cat cat", preferringLocationNear: 0)

        model.noteTextChange(.untracked)

        #expect(!model.searchDomainLost)
        #expect(model.searchDomain == nil)
    }

    // MARK: - Through the real text system (the editor's own edit stream)

    @Test func theDomainSurvivesConvertLineEndingsAndIsLostOnUndo() async {
        let system = EditingAssistIntegrationSupport.makeSystem(text: "a\r\nfoo\r\nfoo\r\nb")
        let window = EditingAssistIntegrationSupport.mountInWindow(system)
        defer { window.orderOut(nil) }
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        defer { withExtendedLifetime(coordinator) {} }
        let model = EditorFindModel(query: "foo")
        model.options = SearchOptions(searchesSelectionOnly: true)
        await model.updateMatches(
            in: system.text,
            selection: NSRange(location: 3, length: 8),
            preferringLocationNear: 0
        )
        #expect(starts(model) == [3, 8])
        system.textChangeObserver = { [weak model] change in model?.noteTextChange(change) }

        #expect(system.convertLineEndings(to: .lineFeed))
        await model.updateMatches(in: system.text, preferringLocationNear: 0)
        #expect(system.text == "a\nfoo\nfoo\nb")
        #expect(starts(model) == [2, 6])

        system.undoManager.undo()
        await model.updateMatches(in: system.text, preferringLocationNear: 0)
        #expect(model.searchDomainLost)
        #expect(starts(model).isEmpty)
    }

    // MARK: - #183 F08: a superseded search is cancelled, not merely ignored

    @Test func aSupersededPathologicalRegexSearchIsCancelledAndTheNewerResultWins() async {
        let model = EditorFindModel(query: "(x+x+)+y")
        model.options = SearchOptions(isRegex: true)
        let pathological = String(repeating: "x", count: 40) + "!"
        let slow = model.beginSearch(in: pathological, preferringLocationNear: 0)
        #expect(model.isSearching)
        let start = ContinuousClock.now

        model.query = "x"
        model.options = SearchOptions(isRegex: false)
        let published = await model.updateMatches(in: "xx", preferringLocationNear: 0)
        let slowPublished = await slow.value

        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(published)
        #expect(!slowPublished)
        #expect(model.matches.count == 2)
        #expect(model.error == nil)
    }

    @Test func aPreferredOccurrenceCannotWidenOrRecreateTheRetainedRegion() async {
        let model = model()
        let text = "🙂 aaa aaaaaa"
        let scope = NSRange(location: 8, length: 4)
        model.query = "aa"
        await model.updateMatches(in: text, selection: scope)
        #expect(starts(model) == [8, 10])
        for location in [9, 7, 11, 12, Int.max] {
            let hit = NSRange(location: location, length: 2)
            let accepted = await model.beginSearch(
                in: text, preferredOccurrence: hit, preferringLocationNear: location
            ).value
            #expect(accepted)
            #expect(model.searchDomain == scope)
            let expected = location == 9 ? [9] : [8, 10]
            #expect(starts(model) == expected)
            await model.updateMatches(in: text)
            #expect(starts(model) == expected)
        }
        let hit = NSRange(location: 9, length: 2)
        model.options.isRegex = true
        _ = await model.beginSearch(in: text, preferredOccurrence: hit, preferringLocationNear: 9).value
        #expect(starts(model) == [8, 10])
        model.options.isRegex = false
        model.noteTextChange(.untracked)
        _ = await model.beginSearch(in: text, preferredOccurrence: hit, preferringLocationNear: 9).value
        #expect(model.searchDomainLost)
        #expect(model.matches.isEmpty)
        #expect(model.replaceCurrentTransaction(with: "z") == nil)
    }
}
