import FileCore
import Foundation
@testable import MacDown2
import Testing
import TextSearch

/// A destructive action belongs to exactly one reviewed dialog.
extension FolderReplaceModelTests {
    @Test func excludedFilesAreNeverTouched() async throws {
        let tree = try TempTree(["a.txt": "foo a", "b.txt": "foo b"])
        let model = await searchedModel(tree, query: "foo")
        model.setIncluded(false, path: "a.txt")
        model.replacement = "bar"
        #expect(model.includedMatchCount == 1)

        model.requestReplace()
        try model.confirmReplace(#require(model.replaceConfirmation).id)
        await waitUntil { model.replaceSummary != nil && model.outcome != nil }

        #expect(try tree.read("a.txt") == "foo a")
        #expect(try tree.read("b.txt") == "bar b")
        #expect(model.replaceSummary?.replacedFiles == 1)
        #expect(model.results.map(\.relativePath) == ["a.txt"])
        #expect(!model.isIncluded(path: "a.txt"))
        #expect(!model.canReplace)
        model.requestReplace()
        #expect(!model.isConfirmingReplace)
    }

    @Test func oldReplaceDialogCannotWriteToANewRoot() async throws {
        let first = try TempTree(["same.txt": "foo A"])
        let second = try TempTree(["same.txt": "foo B"])
        let index = WorkspaceFileIndex()
        await index.rebuild(root: first.root)
        let model = FolderSearchModel(index: index, debounce: .zero)
        model.setRoot(first.root)
        model.query = "foo"
        model.replacement = "bar"
        await waitUntil { model.canReplace }
        model.requestReplace()
        let oldID = try #require(model.replaceConfirmation).id
        let confirmOld = { model.confirmReplace(oldID) }

        await index.rebuild(root: second.root)
        model.setRoot(second.root)
        await waitUntil { model.canReplace }
        #expect(!model.isConfirmingReplace)
        model.requestReplace()
        let currentID = try #require(model.replaceConfirmation).id
        confirmOld()
        model.dismissReplace(oldID)
        await model.replaceTask?.value

        #expect(try first.read("same.txt") == "foo A")
        #expect(try second.read("same.txt") == "foo B")
        #expect(model.replaceConfirmation?.id == currentID)
        model.confirmReplace(currentID)
        await model.replaceTask?.value
        #expect(try second.read("same.txt") == "bar B")
    }

    @Test func changedOrCancelledReviewsCannotAuthorizeWrites() async throws {
        let tree = try TempTree(["a.txt": "foo", "b.txt": "foo"])
        let model = await searchedModel(tree, query: "foo")
        model.isReplaceVisible = true
        model.replacement = "\u{E9}"
        model.requestReplace()
        let original = try #require(model.replaceConfirmation).id
        model.replacement = "e\u{301}"
        #expect(!model.isConfirmingReplace)
        model.requestReplace()
        let bothFiles = try #require(model.replaceConfirmation).id
        model.setIncluded(false, path: "b.txt")
        #expect(!model.isConfirmingReplace)
        model.requestReplace()
        let hidden = try #require(model.replaceConfirmation).id
        model.isReplaceVisible = false
        #expect(!model.isConfirmingReplace)
        model.isReplaceVisible = true
        model.requestReplace()
        let cancelled = try #require(model.replaceConfirmation).id
        model.dismissReplace(cancelled)
        model.requestReplace()
        let current = try #require(model.replaceConfirmation).id
        for old in [original, bothFiles, hidden, cancelled] {
            model.confirmReplace(old)
            #expect(model.replaceConfirmation?.id == current)
            #expect(model.replaceTask == nil)
        }
        model.confirmReplace(current)
        model.confirmReplace(current)
        await model.replaceTask?.value
        #expect(try Array(tree.read("a.txt").utf8) == Array("e\u{301}".utf8))
        #expect(try tree.read("b.txt") == "foo")
        #expect(model.replaceSummary?.replacedFiles == 1)
    }
}
