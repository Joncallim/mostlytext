@testable import FileTree
import Foundation
import Testing

@Test func arrangementFiltersAndFinderSorts() {
    let entries = [
        entry("f10.md"), entry("f2.md"), entry("hidden.md", hidden: true),
        entry("image.png"), entry("folder", directory: true), entry("README"),
    ]
    let result = FileTreeArrangement.arrange(
        entries,
        filter: FileTreeFilter(supportedFilesOnly: true),
        supportedExtensions: ["md"]
    )
    #expect(result.map(\.name) == ["folder", "f2.md", "f10.md"])
}

@MainActor
@Test func ambiguousListingCannotCreateTwoRowsForOnePath() async throws {
    let root = URL(fileURLWithPath: "/tmp/ambiguous-sidebar", isDirectory: true).standardizedFileURL
    let entries = ["é.md", "e\u{301}.md"].map {
        DirectoryEntry(normalizedLexicalParent: root, name: $0, isDirectory: false,
                       isHidden: false, isPackage: false, isSymbolicLink: false)
    }
    try #require(entries[0].url.path == entries[1].url.path)
    try #require(!entries[0].name.utf8.elementsEqual(entries[1].name.utf8))
    let model = FileTreeModel(
        reader: StaticReader(contents: [root: entries]), watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()), supportedExtensions: ["md"]
    )
    defer { model.dispose() }
    await model.setRoot(root)
    #expect(model.rows.isEmpty)
    guard case .rootUnreadable = model.availability else {
        Issue.record("An ambiguous listing should use the retryable read error")
        return
    }
}

@Test func diffInvalidatesAmbiguousInputInsteadOfChoosingOneEntry() {
    let item = entry("test.md")
    let diff = FileTreeDiff.diff(old: [item, item], new: [item])
    #expect(diff.removed == [item, item])
    #expect(diff.added == [item])
    #expect(diff.changed.isEmpty)
}

@Test func diffReportsAttributeChanges() {
    let url = URL(fileURLWithPath: "/tmp/item")
    let old = DirectoryEntry(url: url, isDirectory: false, isHidden: false, isPackage: false, isSymbolicLink: false)
    let new = DirectoryEntry(url: url, isDirectory: true, isHidden: false, isPackage: false, isSymbolicLink: false)
    let diff = FileTreeDiff.diff(old: [old], new: [new])
    #expect(diff.added.isEmpty)
    #expect(diff.removed.isEmpty)
    #expect(diff.changed == [new])
}

@Test func lexicalChildInitializerNormalizesWithoutResolvingSymlinks() {
    let parent = URL(fileURLWithPath: "/tmp/tree/../tree", isDirectory: true)
    let entry = DirectoryEntry(
        lexicalParent: parent,
        name: "folder",
        isDirectory: true,
        isHidden: false,
        isPackage: false,
        isSymbolicLink: false
    )

    #expect(entry.url == URL(fileURLWithPath: "/tmp/tree/folder", isDirectory: true))
    #expect(entry.url.hasDirectoryPath)
}

@Test func namingAllowsCaseOnlyRenameAndRejectsSibling() {
    #expect(FileTreeNaming.validate("Notes.md", existing: ["notes.md"], currentName: "notes.md") == nil)
    #expect(FileTreeNaming.validate("other.md", existing: ["other.md"], currentName: nil) == .nameExists("other.md"))
}

@Test func renamingOneCaseDistinctSiblingCannotOverwriteTheOther() {
    #expect(FileTreeNaming.validate("FOO.md", existing: ["foo.md", "FOO.md"], currentName: "foo.md")
        == .nameExists("FOO.md"))
}

@MainActor
@Test func recentRootReopensValidSymlinkLexicallyWithPhysicalAccessTarget() throws {
    let container = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: container) }
    let target = container.appendingPathComponent("target", isDirectory: true)
    let alias = container.appendingPathComponent("alias", isDirectory: true)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)

    let recents = RecentFolderRoots(preferences: FileTreePreferences(store: MemoryPreferenceStore()))
    recents.record(alias)
    let resolution = try #require(recents.resolve(alias))

    #expect(resolution.lexicalURL == alias.standardizedFileURL)
    #expect(resolution.accessURL == target.standardizedFileURL)
    #expect(recents.roots == [alias.standardizedFileURL])
}

@MainActor
@Test func earlierFolderMoveCannotRefreshAReplacementGrant() throws {
    let parent = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: parent) }
    let first = parent.appendingPathComponent("folder", isDirectory: true)
    let moved = parent.appendingPathComponent("moved", isDirectory: true)
    try FileManager.default.createDirectory(at: first, withIntermediateDirectories: false)
    let settings = FileTreePreferences(store: MemoryPreferenceStore())
    let recents = RecentFolderRoots(preferences: settings)
    recents.record(first)
    let deliver = recents.prepareRemap(from: first)
    try FileManager.default.moveItem(at: first, to: moved)
    try FileManager.default.createDirectory(at: first, withIntermediateDirectories: false)
    recents.record(first)
    try #require(recents.roots == [first])
    deliver(moved)
    let reopened = RecentFolderRoots(preferences: settings)
    #expect(recents.roots == [first])
    #expect(reopened.roots == [first])
    #expect(reopened.resolve(first)?.accessURL == first.resolvingSymlinksInPath().standardizedFileURL)
}

@MainActor
@Test func replacedChildDoesNotReceiveTheOriginalRecentFolderGrant() throws {
    let parent = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: parent) }
    let original = parent.appendingPathComponent("old", isDirectory: true)
    let child = original.appendingPathComponent("sub", isDirectory: true)
    let moved = parent.appendingPathComponent("new", isDirectory: true)
    let replacement = moved.appendingPathComponent("sub", isDirectory: true)
    let displaced = parent.appendingPathComponent("displaced", isDirectory: true)
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    let settings = FileTreePreferences(store: MemoryPreferenceStore())
    let recents = RecentFolderRoots(preferences: settings)
    recents.record(child)
    let expected = try #require(FileTreeRootIdentity(url: child))
    let deliver = recents.prepareRemap(from: original)
    try FileManager.default.moveItem(at: original, to: moved)
    try FileManager.default.moveItem(at: replacement, to: displaced)
    try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: false)
    try #require(FileTreeRootIdentity(url: replacement) != expected)
    deliver(moved)
    let stored = try #require(recents.roots.first)
    let reopened = try #require(recents.resolve(stored))
    #expect(FileTreeRootIdentity(url: reopened.accessURL) == expected)
    #expect(reopened.lexicalURL.standardizedFileURL == displaced.standardizedFileURL)
    let restored = RecentFolderRoots(preferences: settings)
    let restoredName = try #require(restored.roots.first)
    let next = try #require(restored.resolve(restoredName))
    #expect(FileTreeRootIdentity(url: next.accessURL) == expected)
}

@Test func tenThousandEntryListingArrangementAndFlatteningBenchmark() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for index in 0 ..< 10000 {
        guard FileManager.default
            .createFile(atPath: root.appendingPathComponent("item-\(index).md").path, contents: nil)
        else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    let reader = FileSystemDirectoryReader()
    _ = try reader.contents(of: root) // warm metadata and directory-cache path
    let clock = ContinuousClock()
    let start = clock.now
    let listed = try reader.contents(of: root)
    let arranged = FileTreeArrangement.arrange(listed, filter: FileTreeFilter(), supportedExtensions: ["md"])
    let rows = arranged.map { FileTreeRow(entry: $0, depth: 0, isExpanded: false, isLoading: false) }
    let elapsed = start.duration(to: clock.now)

    #expect(rows.count == 10000)
    #if !DEBUG
        #expect(elapsed < .milliseconds(200))
    #endif
}

private func entry(_ name: String, directory: Bool = false, hidden: Bool = false) -> DirectoryEntry {
    DirectoryEntry(
        url: URL(fileURLWithPath: "/tmp/\(name)", isDirectory: directory),
        isDirectory: directory,
        isHidden: hidden,
        isPackage: false,
        isSymbolicLink: false
    )
}
