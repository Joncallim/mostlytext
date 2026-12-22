import FileCore
import Foundation
@testable import MacDown2
import Testing
import TextSearch

extension FolderSearchModelTests {
    @Test func filterChangesInvalidateReviewAndOpenTheSelectedOccurrence() async throws {
        let tree = try TempTree([
            "a.md": "ab ABa AB\r\n😀 AB", "b.txt": "AB", "drafts/note.md": "AB", ".hidden/page.md": "AB",
        ])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = FolderSearchModel(index: index, debounce: .zero)
        model.setRoot(tree.root)
        model.isReplaceVisible = true
        model.query = "AB"
        model.replacement = "X"
        await waitUntil { model.canReplace }
        #expect(model.results.count == 3)
        let previous = try #require(model.presentedResults.first { $0.match.relativePath == "a.md" })
        #expect(previous.match.matches.count == 4)
        model.requestReplace()
        let id = try #require(model.replaceConfirmation?.id)
        model.scope.options.isCaseSensitive = true
        #expect(model.matchRange(in: previous, at: 0) == nil)
        #expect(model.replaceConfirmation == nil)
        model.scope.options.isWholeWord = true
        model.scope.include = " *.md, *.markdown "
        model.scope.exclude = "drafts/**"
        await waitUntil { model.canReplace }
        #expect(model.results.map(\.relativePath) == ["a.md"])
        let selected = try #require(model.presentedResults.first)
        #expect(selected.match.matches.count == 2)
        #expect(model.matchRange(in: selected, at: 1) == NSRange(location: 14, length: 2))
        #expect(model.matchRange(in: selected, at: 2) == nil)
        #expect(model.matchRange(in: selected, at: -1) == nil)
        #expect(selected.match.locations.last?.line == 2)
        #expect(selected.match.locations.last?.column == 3)
        model.scope.includeHidden = true
        await waitUntil { model.canReplace }
        #expect(model.results.map(\.relativePath).sorted() == [".hidden/page.md", "a.md"])
        model.confirmReplace(id)
        #expect(model.replaceTask == nil)
        #expect(try String(contentsOf: tree.root.appendingPathComponent("a.md"), encoding: .utf8)
            == "ab ABa AB\r\n😀 AB")
        model.scope.include = ", ,"
        await waitUntil { model.outcome != nil }
        #expect(model.results.isEmpty)
        #expect(!model.canReplace)
    }

    @Test func regexErrorsAndTruncationBlockReplacement() async throws {
        let tree = try TempTree(["a.txt": String(repeating: "123 ", count: 1001)])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let model = FolderSearchModel(index: index, debounce: .zero)
        model.setRoot(tree.root)
        model.scope.options.isRegex = true
        model.query = "["
        await waitUntil { model.outcome != nil }
        guard case .invalidRegex = model.outcome else {
            Issue.record("invalid regex must be distinguishable from no matches")
            return
        }
        #expect(!model.canReplace)
        model.query = "[0-9]+"
        await waitUntil { model.outcome != nil }
        #expect(model.outcome == .truncated(filesSearched: 1, filesSkipped: 0, matchCount: 1000))
        #expect(!model.canReplace)
        model.requestReplace()
        #expect(model.replaceConfirmation == nil)
        model.scope.options.isRegex = false
        await waitUntil { model.outcome != nil }
        #expect(model.results.isEmpty)
    }
}
