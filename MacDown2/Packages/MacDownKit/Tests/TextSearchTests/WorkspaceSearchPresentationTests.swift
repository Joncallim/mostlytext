import FileCore
import Foundation
import Testing
@testable import TextSearch

@Suite("Folder search result presentation")
struct WorkspaceSearchPresentationTests {
    @Test func ancestorReplacedByLinkCannotProvideSearchContent() async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        let other = try WorkspaceSearchEngineTempTree()
        try tree.write("group/a.txt", text: "original")
        try other.write("a.txt", text: "unrelated marker")
        let index = await tree.makeIndex()
        let directory = tree.root.appendingPathComponent("group")
        try FileManager.default.moveItem(at: directory, to: tree.root.appendingPathComponent("moved"))
        try FileManager.default.createSymbolicLink(at: directory, withDestinationURL: other.root)
        let result = await runFolderSearch(root: tree.root, index: index, query: "marker")
        #expect(result.results.isEmpty)
        #expect(result.outcome == .completed(filesSearched: 0, filesSkipped: 1, matchCount: 0))
    }
}

extension WorkspaceSearchPresentationTests {
    @Test func oneDenseFileCannotCrowdOutEveryOtherFile() async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        try tree.write("a.md", text: String(repeating: "x", count: 1001))
        try tree.write("b.md", text: "x")
        let index = await tree.makeIndex()
        let result = await runFolderSearch(root: tree.root, index: index, query: "x")
        #expect(result.outcome == .truncated(filesSearched: 2, filesSkipped: 0, matchCount: 1001))
        #expect(result.results.map(\.matches.count).sorted() == [1, 1000])
    }
}

extension WorkspaceSearchPresentationTests {
    @Test func positionsUseOriginalUTF16AndHumanColumns() async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        let source = "👨‍👦あe\u{301}tag line\r\ntag one\rtag two\ntail tag"
        try tree.write("note.md", text: source)
        let result = await runFolderSearch(root: tree.root, index: tree.makeIndex(), query: "tag")
        let group = try #require(result.results.first)
        #expect(group.locations.map(\.line) == [1, 2, 3, 4])
        #expect(group.locations.map(\.column) == [4, 1, 1, 6])
        #expect(group.locations.map(\.excerpt) == ["👨‍👦あe\u{301}tag line", "tag one", "tag two", "tail tag"])
        for match in group.matches {
            #expect((source as NSString).substring(with: match.range) == "tag")
        }
    }

    @Test func longLinesKeepContextBoundedWithoutSplittingEmoji() async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        let source = String(repeating: "a", count: 100_000) + "🙂123456789012345x" + String(repeating: "🫚", count: 500)
        try tree.write("note.md", text: source)
        let result = await runFolderSearch(root: tree.root, index: tree.makeIndex(), query: "x")
        let hit = try #require(result.results.first?.locations.first)
        #expect(hit.column == 100_017)
        #expect(hit.excerpt.utf16.count <= 96)
        #expect(hit.excerpt.contains("123456789012345x🫚"))
        #expect(!hit.excerpt.contains("\u{FFFD}"))
    }
}

extension WorkspaceSearchPresentationTests {
    @Test func manyOverlappingWildcardChoicesStillRespectTheFinalLiteral() {
        let pattern = String(repeating: "*a", count: 10) + "b"
        let name = String(repeating: "a", count: 18)
        #expect(!GlobPattern.matches(pattern: pattern, text: name))
        #expect(GlobPattern.matches(pattern: pattern, text: name + "b"))
    }
}

extension WorkspaceSearchPresentationTests {
    @Test func indexedDirectoryAliasesAreReadableButRetargetingRequiresARefresh() async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        let selected = try WorkspaceSearchEngineTempTree()
        let different = try WorkspaceSearchEngineTempTree()
        try selected.write("nested/a.txt", text: "known alias")
        try different.write("nested/a.txt", text: "another target")
        let alias = tree.root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: selected.root)
        let index = await tree.makeIndex()
        let first = await runFolderSearch(root: tree.root, index: index, query: "known")
        #expect(first.results.map(\.relativePath) == ["link/nested/a.txt"])
        #expect(first.results.first?.locations.first?.excerpt == "known alias")
        try FileManager.default.removeItem(at: alias)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: different.root)
        let stale = await runFolderSearch(root: tree.root, index: index, query: "another")
        #expect(stale.results.isEmpty)
        #expect(stale.outcome == .completed(filesSearched: 0, filesSkipped: 1, matchCount: 0))
        await index.rebuild(root: tree.root)
        let fresh = await runFolderSearch(root: tree.root, index: index, query: "another")
        #expect(fresh.results.first?.locations.first?.excerpt == "another target")
    }
}

extension WorkspaceSearchPresentationTests {
    @Test func finalReadCancellationIsNeverACompleteSearch() async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        try tree.write("last.md", text: "data")
        let engine = WorkspaceSearchEngine(seams: .init(readSnapshot: { _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            return nil
        }))
        let index = await tree.makeIndex()
        let outcome = await Task {
            await engine.search(root: tree.root, index: index, query: "data", options: .init()) { _ in
                Issue.record("a cancelled read must never stream")
            }
        }.value
        #expect(outcome == .cancelled)
    }

    @Test func equalBytesInADifferentFileRequireAFreshReview() async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        try tree.write("a.md", text: "word")
        let first = await searchResults(tree, query: "word")
        let plan = try #require(plans(first, replacement: "edited").first)
        try tree.write("a.md", text: "word")
        let current = try FileStore().readRevision(from: tree.root.appendingPathComponent("a.md"))
        try #require(current.fileObjectID != plan.revision.fileObjectID)
        let engine = WorkspaceReplaceEngine()
        #expect(await engine.preview(root: tree.root, plan: plan) == .changedSinceSearch)
        let results = await engine.replace(root: tree.root, plans: [plan])
        #expect(results.first?.outcome == .skippedChangedSinceSearch)
        #expect(try read(tree, "a.md") == "word")
    }

    @Test func equivalentSpellingsCannotBypassAnExclusion() {
        let names = ["caf\u{E9}.md", "cafe\u{301}.md"]
        for pattern in names {
            for name in names {
                let path = IndexedPath(relativePath: "notes/" + name, basename: name)
                #expect(!FolderSearchFilter(excludeGlobs: [pattern]).matches(path))
                #expect(!FolderSearchFilter(excludeGlobs: ["**/" + pattern]).matches(path))
            }
        }
    }

    @Test func excerptStartsAtACharacterAndAccountsForInteriorMatches() throws {
        let prefix = "e\u{301}" + String(repeating: "a", count: 15)
        let text = prefix + "hit"
        let hit = SearchMatch(range: (text as NSString).range(of: "hit"))
        let first = try #require(FolderSearchLocation.collect(in: text, for: [hit])?.first)
        #expect(!first.excerpt.hasPrefix("\u{301}"))
        let suffix = "hit" + String(repeating: "a", count: 76) + "e\u{301}"
        let start = SearchMatch(range: NSRange(location: 0, length: 3))
        let clipped = try #require(FolderSearchLocation.collect(in: suffix, for: [start])?.first)
        #expect(clipped.excerpt == String(suffix.dropLast()))
        let combined = "x" + String(repeating: "\u{301}", count: 90) + "\u{302}more"
        let interior = SearchMatch(range: NSRange(location: 91, length: 1))
        let second = try #require(FolderSearchLocation.collect(in: combined, for: [interior])?.first)
        #expect(second.excerpt.unicodeScalars.contains("\u{302}"))
        #expect(second.excerpt.utf16.count <= 96)
    }
}

extension WorkspaceSearchPresentationTests {
    @Test(arguments: [false, true])
    func movingAnIndexedDirectoryAndReplacingItWithALinkRequiresRefresh(underAlias: Bool) async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        let linked = try WorkspaceSearchEngineTempTree()
        let other = try WorkspaceSearchEngineTempTree()
        let selected = underAlias ? linked : tree
        try selected.write("group/a.txt", text: "original")
        if underAlias {
            try FileManager.default.createSymbolicLink(
                at: tree.root.appendingPathComponent("linked"), withDestinationURL: linked.root
            )
        }
        let index = await tree.makeIndex()
        let directory = selected.root.appendingPathComponent("group")
        let moved = other.root.appendingPathComponent("moved")
        try FileManager.default.moveItem(at: directory, to: moved)
        try FileManager.default.createSymbolicLink(at: directory, withDestinationURL: moved)
        try other.write("moved/a.txt", text: "outside")
        let result = await runFolderSearch(root: tree.root, index: index, query: "outside")
        #expect(result.results.isEmpty)
        #expect(result.outcome == .completed(filesSearched: 0, filesSkipped: 1, matchCount: 0))
    }

    @Test func retainedRootCannotBeReboundThroughANewAlias() async throws {
        let tree = try WorkspaceSearchEngineTempTree()
        let other = try WorkspaceSearchEngineTempTree()
        try tree.write("group/a.txt", text: "original")
        let index = await tree.makeIndex()
        let authority = try FileStoreRootAuthority(root: tree.root)
        let moved = other.root.appendingPathComponent("moved")
        try FileManager.default.moveItem(at: tree.root, to: moved)
        try FileManager.default.createSymbolicLink(at: tree.root, withDestinationURL: moved)
        try other.write("moved/group/a.txt", text: "outside")
        let result = await WorkspaceSearchEngine().search(
            root: tree.root, index: index, rootAuthority: authority, query: "outside", options: .init()
        ) { _ in Issue.record("stale search published after the selected root moved") }
        #expect(result == .completed(filesSearched: 0, filesSkipped: 1, matchCount: 0))
    }
}
