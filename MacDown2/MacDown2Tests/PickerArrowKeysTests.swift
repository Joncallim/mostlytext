import EditorCore
import Foundation
@testable import MacDown2
import Testing
import TextFilters
import TextSearch

@MainActor
struct PickerArrowKeysTests {
    @Test func snippetArrowsReadTheCurrentNameWithoutEditingTheQuery() {
        let model = SnippetPickerModel(snippets: [
            Snippet(id: "a", name: "Alpha Block", body: "A"),
            Snippet(id: "b", name: "Beta Link", body: "B"),
            Snippet(id: "c", name: "Gamma Block", body: "C"),
        ])
        let keys = PickerArrowKeys.snippets(model)
        var labels: [String] = []
        model.query = "block"
        keys.move(by: -1) { labels.append($0) }
        #expect(model.selectedSnippet?.id == "c")
        #expect(model.query == "block")
        model.query = "beta"
        keys.move(by: 1) { labels.append($0) }
        model.query = "zzz"
        keys.move(by: -1) { labels.append($0) }
        #expect(labels == ["Gamma Block", "Beta Link"])
    }

    @Test func commandArrowsReadTheVisibleActionAndIdentifyAuthoredCommands() {
        let filter = TextFilterCommand(id: "test", name: "Café", executableURL: URL(fileURLWithPath: "/unused"))
        let model = CommandPaletteModel(
            appCommands: [AppPaletteCommand(id: "open", title: "Ouvrir") { _, _ in }],
            discoverTextFilters: { [filter] }
        )
        let keys = PickerArrowKeys.commands(model, Locale(identifier: "fr"))
        var labels: [String] = []
        model.refreshRows()
        keys.move(by: -1) { labels.append($0) }
        #expect(model.rows[safe: model.selectedIndex]?.kind == .textFilter)
        keys.move(by: 1) { labels.append($0) }
        model.query = "no match"
        keys.move(by: 1) { labels.append($0) }
        #expect(labels == ["Café, commande personnalisée", "Ouvrir"])
    }

    @Test func quickOpenIdentifiesTheFolderAndIgnoresAStaleMatch() async {
        let model = QuickOpenModel { query in
            let rows = [
                IndexedPath(relativePath: query, basename: query),
                IndexedPath(relativePath: "second/" + query, basename: query),
            ]
            return .init(paths: rows, isUnavailable: false)
        }
        let keys = PickerArrowKeys.files(model, Locale(identifier: "fr"))
        var labels: [String] = []
        model.query = "old.txt"
        await model.pendingQueryForTesting?.value
        keys.move(by: 1) { labels.append($0) }
        #expect(labels == ["old.txt, second/old.txt"])

        // No suspension here. The old rows remain visible while the new
        // query is pending, but Return cannot open either one.
        model.query = "new.txt"
        #expect(model.isSearching)
        #expect(model.results.first?.basename == "old.txt")
        keys.move(by: -1) { labels.append($0) }
        #expect(labels.count == 1)
        await model.pendingQueryForTesting?.value
        keys.move(by: -1) { labels.append($0) }
        #expect(labels == ["old.txt, second/old.txt", "new.txt, second/new.txt"])
        keys.move(by: 1) { labels.append($0) }
        #expect(labels.last == "new.txt")
    }
}
