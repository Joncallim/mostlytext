import Foundation
import Testing
@testable import TextSearch

@Suite("WorkspaceFileIndex")
struct WorkspaceFileIndexTests {
    /// A real temporary directory tree, torn down after the test.
    private final class TempTree {
        let root: URL

        init(_ build: (URL) throws -> Void) throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try build(root)
        }

        deinit {
            try? FileManager.default.removeItem(at: root)
        }

        func write(_ relativePath: String) throws {
            let url = root.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data().write(to: url)
        }
    }

    /// #183 F18: a root that vanished must read as unavailable, not as an empty
    /// workspace, and must not leave the previous snapshot's rows queryable.
    @Test func aVanishedRootFailsTheIndexAndDropsTheStaleSnapshot() async throws {
        let tree = try TempTree { _ in }
        try tree.write("keep.txt")
        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        #expect(await index.state == .ready(count: 1))

        try FileManager.default.removeItem(at: tree.root)
        await index.rebuild(root: tree.root)

        guard case .failed = await index.state else {
            await Issue.record("expected .failed, got \(index.state)")
            return
        }
        #expect(await index.query("keep").isEmpty)
        #expect(await index.allPaths().isEmpty)
    }

    @Test func aGenuinelyEmptyRootIsReadyNotFailed() async throws {
        let tree = try TempTree { _ in }
        let index = WorkspaceFileIndex()

        await index.rebuild(root: tree.root)

        #expect(await index.state == .ready(count: 0))
    }

    @Test func indexesRegularFilesRecursively() async throws {
        let tree = try TempTree { root in
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
        try tree.write("a.txt")
        try tree.write("sub/b.txt")
        try tree.write("sub/nested/c.txt")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let results = await index.query("")
        #expect(Set(results.map(\.relativePath)) == ["a.txt", "sub/b.txt", "sub/nested/c.txt"])
    }

    @Test func excludesDefaultDirectories() async throws {
        let tree = try TempTree { _ in }
        try tree.write("keep.txt")
        try tree.write(".git/HEAD")
        try tree.write("node_modules/pkg/index.js")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let results = await index.query("")
        #expect(results.map(\.relativePath) == ["keep.txt"])
    }

    @Test func excludesHiddenFiles() async throws {
        let tree = try TempTree { _ in }
        try tree.write("visible.txt")
        try tree.write(".hidden")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let results = await index.query("")
        #expect(results.map(\.relativePath) == ["visible.txt"])
    }

    /// Hidden entries are indexed (tagged, not dropped by the walk itself —
    /// see `IndexedPath.isHidden`'s own doc comment), so folder search
    /// (`WorkspaceSearchEngine`, Slice 7, issue #112's own "hidden-file
    /// toggle") can opt into them via `allPaths(includeHidden: true)`
    /// without a second directory walk, while Quick Open's `query(_:)`
    /// keeps excluding them unconditionally (`excludesHiddenFiles` above)
    /// regardless of this same underlying data.
    @Test func allPathsIncludeHiddenSurfacesHiddenEntriesQuickOpenNeverDoes() async throws {
        let tree = try TempTree { _ in }
        try tree.write("visible.txt")
        try tree.write(".hidden")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)

        let defaultPaths = await index.allPaths()
        #expect(defaultPaths.map(\.relativePath) == ["visible.txt"], "default matches Quick Open's own behavior")

        let withHidden = await Set(index.allPaths(includeHidden: true).map(\.relativePath))
        #expect(withHidden == ["visible.txt", ".hidden"])

        // Quick Open itself is unaffected either way -- there is no way to
        // ask `query(_:)` for hidden entries.
        #expect(await index.query("").map(\.relativePath) == ["visible.txt"])
    }

    /// A non-dotfile INSIDE a hidden directory (e.g. `.github/workflows/`)
    /// must itself be treated as hidden too, matching how every comparable
    /// tool (ripgrep, VS Code, `.gitignore`) treats hidden directories --
    /// not just files whose own basename starts with `.`.
    @Test func filesInsideAHiddenDirectoryAreThemselvesTaggedHidden() async throws {
        let tree = try TempTree { _ in }
        try tree.write("visible.txt")
        try tree.write(".github/workflows/ci.yml")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)

        #expect(await index.query("").map(\.relativePath) == ["visible.txt"])
        let withHidden = await Set(index.allPaths(includeHidden: true).map(\.relativePath))
        #expect(withHidden == ["visible.txt", ".github/workflows/ci.yml"])
    }

    @Test func cancelledQueriesReturnNoRowsAndLeaveTheIndexIntact() async {
        let index = WorkspaceFileIndex()
        let file = IndexedPath(relativePath: "alpha.md", basename: "alpha.md")
        await index.seedForTesting([file])
        let original = await index.querySnapshot("al")
        for query in ["", "al"] {
            let cancelled = await Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await index.querySnapshot(query)
            }.value
            #expect(cancelled.paths.isEmpty)
            #expect(cancelled.state == original.state)
            #expect(cancelled.publishedGeneration == original.publishedGeneration)
        }
        #expect(await index.query("al") == [file])
    }

    @Test func queryRanksFuzzyMatches() async throws {
        let tree = try TempTree { _ in }
        try tree.write("WindowCoordinator.swift")
        try tree.write("unrelated.swift")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let results = await index.query("wico")
        #expect(results.first?.relativePath == "WindowCoordinator.swift")
    }

    @Test func recentRelativePathBreaksATieInFavorOfTheRecentFile() async throws {
        // Both basenames are non-prefix subsequence matches for "xax" at the
        // identical position (1), so `FuzzyPathScore` gives them an
        // identical base score — without a bonus, `query`'s own path-string
        // tiebreak would rank "1xax.txt" first (alphabetically earlier).
        // Marking "2xax.txt" recent must be what flips that order, not mere
        // coincidence.
        let tree = try TempTree { _ in }
        try tree.write("1xax.txt")
        try tree.write("2xax.txt")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let results = await index.query("xax", recentRelativePaths: ["2xax.txt"])

        #expect(results.map(\.relativePath) == ["2xax.txt", "1xax.txt"])
    }

    @Test func recentRelativePathBonusNeverOutranksAHigherMatchTier() async throws {
        // Issue #112's own ordering: "exact basename, ... then recent/
        // open-file bonus" -- the bonus must only break ties WITHIN a tier,
        // never promote a lower tier above a higher one. "axc" is an exact
        // basename match (score 1000); "a/xc.txt" only matches via its path
        // (basename "xc.txt" is missing the query's own "a", so the
        // basename-level checks never run at all -- see
        // `FuzzyPathScore.score`'s own ASCII-bitmask gate), scoring well
        // under 100. Marking the low-tier match recent (+10) must not be
        // anywhere near enough to leapfrog the untouched exact match.
        let tree = try TempTree { _ in }
        try tree.write("axc")
        try tree.write("a/xc.txt")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let results = await index.query("axc", recentRelativePaths: ["a/xc.txt"])

        #expect(results.first?.relativePath == "axc")
    }

    @Test func boundedRankingMatchesFullSortAcrossBatches() async {
        let index = WorkspaceFileIndex()
        let names = ["Alpha", "Beta", "Àlpha", "Élan", "Gamma"]
        let firstExactTie = IndexedPath(relativePath: "000-tie.txt", basename: "Alpha.txt")
        let laterExactTie = IndexedPath(relativePath: "000-tie.txt", basename: "Alps.txt")
        let paths = [
            firstExactTie, IndexedPath(relativePath: "999-lower.txt", basename: "After.txt"),
        ] + (0 ..< 240).reversed().map { number in
            let basename = "\(names[number % names.count])-\(number).txt"
            return IndexedPath(relativePath: "folder/\(basename)", basename: basename, isHidden: number % 7 == 0)
        } + [laterExactTie]
        let recent: Set = ["folder/Alpha-5.txt", "folder/Àlpha-232.txt", "folder/Élan-13.txt"]
        await index.seedForTesting(paths)

        #expect(await index.query("a", limit: 1) == [firstExactTie])
        #expect(await index.query("a", limit: -1).isEmpty)
        for query in ["a", "al", "folder", "é", "z"] {
            let ranked = paths.filter { !$0.isHidden }.compactMap { path -> (IndexedPath, Double)? in
                guard let score = FuzzyPathScore.score(query: query, path: path.relativePath, basename: path.basename)
                else { return nil }
                return (path, score + (recent.contains(path.relativePath) ? 10 : 0))
            }.sorted { $0.1 == $1.1 ? $0.0.relativePath < $1.0.relativePath : $0.1 > $1.1 }
            for limit in [0, 1, 5, 100, 200, 1000] {
                let expected = ranked.prefix(limit).map(\.0)
                #expect(await index.query(query, limit: limit, recentRelativePaths: recent) == expected)
            }
        }
    }

    @Test func queryLimitCapsResults() async throws {
        let tree = try TempTree { _ in }
        for index in 0 ..< 20 {
            try tree.write("file\(index).txt")
        }

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let results = await index.query("file", limit: 5)
        #expect(results.count == 5)
    }

    @Test func symlinkLoopDoesNotHang() async throws {
        let tree = try TempTree { root in
            let looped = root.appendingPathComponent("looped", isDirectory: true)
            try FileManager.default.createDirectory(at: looped, withIntermediateDirectories: true)
            // A symlink inside `looped` pointing back to `looped` itself.
            try FileManager.default.createSymbolicLink(
                at: looped.appendingPathComponent("self"),
                withDestinationURL: looped
            )
        }
        try tree.write("real.txt")

        let index = WorkspaceFileIndex()
        // The real assertion is that this call returns at all (a symlink
        // loop with no guard would recurse forever). This only genuinely
        // exercises the loop guard if "self" is correctly classified as a
        // directory in the first place -- see
        // `symlinkedDirectoryIsTraversedAndItsFilesAreIndexed` below for
        // that classification, tested directly.
        await index.rebuild(root: tree.root)
        let results = await index.query("")
        #expect(results.contains { $0.relativePath == "real.txt" })
    }
}

extension WorkspaceFileIndexTests {
    @Test func symlinkedDirectoryIsTraversedAndItsFilesAreIndexed() async throws {
        // Resource values describe the LINK itself on some file systems, so
        // querying `.isDirectoryKey` on an unresolved symlink URL can
        // report `false` even when its target is a directory. Without
        // resolving the target first, a symlinked directory would be
        // misclassified as a file and its entire subtree silently dropped.
        let realDir = try TempTree { _ in }
        try realDir.write("target.txt")

        let tree = try TempTree { root in
            try FileManager.default.createSymbolicLink(
                at: root.appendingPathComponent("linked", isDirectory: true),
                withDestinationURL: realDir.root
            )
        }

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        let results = await index.query("")
        #expect(results.map(\.relativePath) == ["linked/target.txt"])
        let row = try #require(results.first)
        #expect(row.matchesIndexedParent(under: tree.root))
        let other = try TempTree { _ in }
        try other.write("target.txt")
        let link = tree.root.appendingPathComponent("linked", isDirectory: true)
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other.root)
        #expect(!row.matchesIndexedParent(under: tree.root))
        await index.rebuild(root: tree.root)
        let updated = await index.query("")
        let newRow = try #require(updated.first)
        #expect(newRow.matchesIndexedParent(under: tree.root))
    }

    @Test func rapidSupersedingRebuildsSettleOnOneRootWithoutCorruption() async throws {
        // `async let` gives no guarantee about which of two concurrently
        // issued actor calls actually runs its (generation-incrementing)
        // synchronous prefix first -- an earlier version of this test
        // asserted a SPECIFIC winner ("treeB always wins") and was
        // observed to fail intermittently because of exactly that. The
        // property the generation counter actually, deterministically
        // guarantees is corruption-avoidance: whichever rebuild's prefix
        // runs chronologically LAST is the one whose result survives, and
        // the other's -- even if its own walk finishes later -- is
        // discarded outright, never merged in. So the only thing this test
        // can correctly assert is "exactly one tree's contents, never a mix
        // of both."
        let treeA = try TempTree { _ in }
        try treeA.write("a1.txt")
        try treeA.write("a2.txt")

        let treeB = try TempTree { _ in }
        try treeB.write("b1.txt")

        let index = WorkspaceFileIndex()
        async let first: Void = index.rebuild(root: treeA.root)
        async let second: Void = index.rebuild(root: treeB.root)
        _ = await (first, second)

        let results = await Set(index.query("").map(\.relativePath))
        let isExactlyTreeA = results == ["a1.txt", "a2.txt"]
        let isExactlyTreeB = results == ["b1.txt"]
        #expect(
            isExactlyTreeA || isExactlyTreeB,
            "expected exactly one tree's contents with no corruption, got \(results)"
        )
    }

    @Test func stateReflectsBuildProgress() async throws {
        let tree = try TempTree { _ in }
        try tree.write("a.txt")

        let index = WorkspaceFileIndex()
        let initialState = await index.state
        #expect(initialState == .empty)

        await index.rebuild(root: tree.root)
        let finalState = await index.state
        #expect(finalState == .ready(count: 1))
    }

    @Test func clearDiscardsTheSnapshotAndReturnsToEmpty() async throws {
        let tree = try TempTree { _ in }
        try tree.write("a.txt")

        let index = WorkspaceFileIndex()
        await index.rebuild(root: tree.root)
        #expect(await index.state == .ready(count: 1))

        await index.clear()

        #expect(await index.state == .empty)
        #expect(await index.query("").isEmpty)
    }
}
