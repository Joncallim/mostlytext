@testable import EditorCore
import Foundation
import Testing
import TextSearch

@MainActor
struct EditorFindOwnershipTests {
    @Test func closingTheBarRetiresTheOldSelectionScopeAndLiveText() async {
        let model = EditorFindModel(query: "cat", options: SearchOptions(searchesSelectionOnly: true))
        model.isActive = true
        let text = "cat cat"
        await model.updateMatches(in: text, selection: NSRange(location: 4, length: 3))
        #expect(model.matchesAreCurrent(forLiveText: text))
        model.isActive = false
        #expect(model.matches.isEmpty)
        #expect(model.currentMatch == nil)
        #expect(model.dismissedAnchor == 4)
        model.isActive = true
        #expect(model.query == "cat")
        #expect(model.searchDomain == nil)
        #expect(!model.matchesAreCurrent(forLiveText: text))
        await model.updateMatches(in: text)
        #expect(model.matchCount == 2)
    }

    @Test func evictingTheTabOrWindowRevokesOutstandingMatchAuthority() async {
        for entireWindow in [false, true] {
            let store = EditorFindModelStore()
            let retained = store.model(for: "original")
            retained.query = "abc"
            retained.isActive = true
            await retained.updateMatches(in: "abc")
            #expect(retained.matchesAreCurrent(forLiveText: "abc"))
            if entireWindow {
                store.evictAll()
            } else {
                store.evict("original")
            }
            #expect(!retained.isActive)
            #expect(!retained.matchesAreCurrent(forLiveText: "abc"))
            #expect(store.model(for: "original") !== retained)
        }
    }

    @Test func anImmediateCloseAndReopenCannotReviveAnOlderPublication() async {
        let model = EditorFindModel(query: "cat")
        model.isActive = true
        let first = model.beginSearch(in: "dog cat")
        model.isActive = false
        model.isActive = true
        let second = model.beginSearch(in: "cat dog")
        #expect(await second.value)
        #expect(await !first.value)
        #expect(model.matchesAreCurrent(forLiveText: "cat dog"))
        #expect(!model.matchesAreCurrent(forLiveText: "dog cat"))
        #expect(model.currentMatch?.range == NSRange(location: 0, length: 3))
        #expect(!model.isSearching)
    }

    @Test func aRequestCannotCommitBeforeAChangedInputStartsItsOwnRefresh() async {
        let value = "Å A Å"
        for change in 0 ..< 3 {
            let model = EditorFindModel(query: "Å", options: SearchOptions(searchesSelectionOnly: true))
            model.isActive = true
            let request = model.beginSearch(in: value, selection: NSRange(location: 0, length: 3))
            switch change {
            case 0: model.query = "Å" // Canonically equivalent, literally different.
            case 1: model.options.isCaseSensitive.toggle()
            default: model.noteTextChange(.untracked)
            }
            #expect(await !request.value)
            #expect(!model.isSearching)
            #expect(!model.matchesAreCurrent(forLiveText: value))
            #expect(model.currentMatch == nil)
        }
    }

    @Test func anEvictedModelCannotPublishEvenAfterAReplacementTabOpens() async {
        let store = EditorFindModelStore()
        let first = store.model(for: "one")
        first.query = "a"
        first.isActive = true
        let original = first.beginSearch(in: "abc")
        store.evict("one")
        let replacement = store.model(for: "one")
        replacement.query = "b"
        replacement.isActive = true
        #expect(await replacement.updateMatches(in: "abc"))
        #expect(await !original.value)
        #expect(first.matches.isEmpty)
        #expect(replacement.currentMatch?.range == NSRange(location: 1, length: 1))
    }

    @Test func mountedScopeSurvivesItsOwnRevealButNotAHiddenReplacement() async {
        let model = EditorFindModel(query: "cat", options: SearchOptions(searchesSelectionOnly: true))
        model.isActive = true
        let text = "cat cat cat"
        let selected = NSRange(location: 0, length: 7)
        await model.updateMatches(in: text, selection: selected)
        #expect(model.currentMatch?.range.length == 3)
        model.reconcileRemount(in: text)
        await model.updateMatches(in: text)
        #expect(model.searchDomain == selected)
        #expect(model.matchCount == 2)
        model.reconcileRemount(in: "cat dog cat")
        #expect(model.searchDomainLost)
        await model.updateMatches(in: "cat dog cat")
        #expect(model.matches.isEmpty)
        #expect(model.replaceAllTransaction(with: "new") == nil)
        model.reconcileRemount(in: text)
        #expect(model.searchDomainLost)
    }

    @Test func firstVisibleMatchIncludesMultilineAndSkipsTheExpiredPrefix() {
        let matches = (0 ..< 202).map { SearchMatch(range: NSRange(location: $0 * 13, length: $0 % 12)) }
        #expect([SearchMatch]().firstVisibleMatch(at: 0) == 0)
        for offset in 0 ... 2640 {
            let expected = matches.firstIndex { NSMaxRange($0.range) > offset } ?? matches.count
            #expect(matches.firstVisibleMatch(at: offset) == expected)
        }
    }

    @Test func aRemountDuringTheFirstSearchRetainsOnlyAnUnchangedDomain() async {
        let range = NSRange(location: 0, length: 7)
        for (next, expected) in [("cat cat cat", 2), ("cat dog cat", 0)] {
            let find = EditorFindModel(query: "cat", options: SearchOptions(searchesSelectionOnly: true))
            find.isActive = true
            let request = find.beginSearch(in: "cat cat cat", selection: range)
            find.cancelPendingSearch()
            find.reconcileRemount(in: next)
            #expect(await !request.value)
            #expect(await find.updateMatches(in: next))
            #expect(find.matchCount == expected)
            #expect(find.searchDomainLost == (expected == 0))
        }
    }

    @Test func aPostReplacementRequestKeepsItsAnchorAcrossAnExactTextRefresh() async {
        let find = EditorFindModel(query: "cat")
        let next = find.beginSearch(in: "cat! cat", preferringLocationNear: 4)
        #expect(find.hasCurrentOrPendingSearch(in: "cat! cat"))
        #expect(!find.matchesAreCurrent(forLiveText: "cat! cat"))
        #expect(!find.hasCurrentOrPendingSearch(in: "cat? cat"))
        #expect(await next.value)
        #expect(find.hasCurrentOrPendingSearch(in: "cat! cat"))
        #expect(find.currentMatch?.range.location == 5)
        find.options.isWholeWord.toggle()
        #expect(!find.hasCurrentOrPendingSearch(in: "cat! cat"))
    }

    @Test func aGeometryChangeBeforeSuspensionKeepsTheRemappedSelection() async {
        let find = EditorFindModel(query: "cat", options: SearchOptions(searchesSelectionOnly: true))
        let domain = NSRange(location: 4, length: 3)
        await find.updateMatches(in: "cat cat", selection: domain)
        find.noteTextChange(.edit(range: NSRange(location: 3, length: 0), replacementLength: 1))
        find.suspendView(in: "cat! cat")
        find.reconcileRemount(in: "cat! cat")
        await find.updateMatches(in: "cat! cat")
        #expect(find.matches.map(\.range.location) == [5])
    }
}

extension EditorFindOwnershipTests {
    @Test func aRewriteConsumingTheSelectionAndOutsideTextCannotBroadenReplaceAll() async {
        let original = #"{"a":"cat","b":"cat"}"#
        let replacement = #"{"a": "cat", "b": "cat"}"#
        let selection = (original as NSString).range(of: "cat")
        let model = EditorFindModel(query: "cat", options: SearchOptions(searchesSelectionOnly: true))
        model.isActive = true
        await model.updateMatches(in: original, selection: selection)
        #expect(model.matchCount == 1)
        model.noteTextChange(.edit(
            range: NSRange(location: 0, length: original.utf16.count),
            replacementLength: replacement.utf16.count
        ))
        #expect(model.searchDomainLost)
        #expect(model.searchDomain == nil)
        await model.updateMatches(in: replacement)
        #expect(model.matchCount == 0)
        #expect(model.replaceAllTransaction(with: "dog") == nil)
        let newSelection = (replacement as NSString).range(of: "cat")
        await model.updateMatches(in: replacement, selection: newSelection)
        #expect(model.matchCount == 1)
        #expect(model.currentMatch?.range == newSelection)
        #expect(model.replaceAllTransaction(with: "dog") != nil)
    }

    @Test func onlyReplacingTheExactSelectionKeepsItsDomainWhenAllSelectedTextIsRewritten() async {
        let model = EditorFindModel(query: "a", options: SearchOptions(searchesSelectionOnly: true))
        let selected = NSRange(location: 2, length: 2)
        for start in [0, 2] {
            for end in [4, 6] {
                await model.updateMatches(in: "aaaaaa", selection: selected)
                let change = NSRange(location: start, length: end - start)
                model.noteTextChange(.edit(range: change, replacementLength: 3))
                #expect(model.searchDomainLost == (change != selected))
                if change == selected {
                    #expect(model.searchDomain == NSRange(location: 2, length: 3))
                }
            }
        }
    }
}
