@testable import FileTree
import Foundation
import Testing

@MainActor
@Test func renamingTheRootRestartsItsLoadedRootWatcher() async {
    let root = URL(fileURLWithPath: "/tmp/root-before-rename", isDirectory: true)
    let renamed = URL(fileURLWithPath: "/tmp/root-after-rename", isDirectory: true)
    let watcher = RecordingWatching()
    let model = FileTreeModel(
        reader: StaticReader(contents: [root: [], renamed: []]),
        watcher: watcher,
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )

    await model.setRoot(root)
    model.itemWasRenamed(from: root, to: renamed)

    #expect(model.root == renamed.standardizedFileURL)
    #expect(model.watchedDirectoryCount == 1)
    #expect(watcher.activeCount == 1)
    #expect(watcher.totalWatchCount == 2)
}

@MainActor
@Test func watcherCountStaysBoundedThroughCollapseChurnAndTearDown() async {
    let root = URL(fileURLWithPath: "/tmp/watcher-churn", isDirectory: true)
    let parent = root.appendingPathComponent("parent", isDirectory: true)
    let child = parent.appendingPathComponent("child", isDirectory: true)
    let watcher = RecordingWatching()
    let model = FileTreeModel(
        reader: StaticReader(contents: [
            root: [directory(parent)],
            parent: [directory(child)],
            child: [],
        ]),
        watcher: watcher,
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )

    await model.setRoot(root)
    for _ in 0 ..< 10 {
        await model.expand(parent)
        await model.expand(child)
        #expect(model.watchedDirectoryCount == 3)
        #expect(watcher.activeCount == 3)

        model.collapse(child)
        model.collapse(parent)
        #expect(model.watchedDirectoryCount == 1)
        #expect(watcher.activeCount == 1)
    }

    model.tearDown()
    #expect(model.watchedDirectoryCount == 0)
    #expect(watcher.activeCount == 0)
}

@MainActor
@Test func collapsedRowsLoseTheirSelectionRenameAndOpenIntent() async {
    let root = URL(fileURLWithPath: "/tmp/visible-row-root", isDirectory: true)
    let folder = root.appendingPathComponent("folder", isDirectory: true)
    let note = folder.appendingPathComponent("note.md")
    let model = FileTreeModel(
        reader: StaticReader(contents: [root: [directory(folder)], folder: [file(note)]]),
        watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(root)
    await model.expand(folder)
    #expect(model.containsCurrentNode(note))

    model.selectedURL = note
    model.renamingURL = note
    model.pendingOpenURL = note
    model.collapse(folder)
    #expect(model.containsCurrentNode(folder))
    #expect(!model.containsCurrentNode(note))
    #expect(model.selectedURL == nil && model.renamingURL == nil && model.pendingOpenURL == nil)

    await model.expand(folder)
    #expect(model.containsCurrentNode(note))
    #expect(model.selectedURL == nil && model.renamingURL == nil && model.pendingOpenURL == nil)
}

@MainActor
@Test func aDisposedTreeDoesNotReopenWatchesForAQueuedRefresh() async {
    let root = URL(fileURLWithPath: "/tmp/disposed-tree-root", isDirectory: true)
    let watcher = RecordingWatching()
    let model = FileTreeModel(
        reader: StaticReader(contents: [root: [file(root.appendingPathComponent("note.md"))]]),
        watcher: watcher,
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(root)
    #expect(watcher.totalWatchCount == 1)

    model.dispose()
    model.rebuildForPreferencesChange()
    #expect(model.rows.isEmpty)
    await model.rescanExpandedDirectories()
    #expect(watcher.totalWatchCount == 1)
    #expect(model.watchedDirectoryCount == 0)
    #expect(watcher.activeCount == 0)
}

@MainActor
@Test func aRetiredWatcherCannotEvictItsReplacement() async throws {
    let root = URL(fileURLWithPath: "/tmp/retired-watch-root", isDirectory: true)
    let folder = root.appendingPathComponent("folder", isDirectory: true)
    let note = folder.appendingPathComponent("note.md")
    let model = FileTreeModel(
        reader: StaticReader(contents: [root: [directory(folder)], folder: [file(note)]]),
        watcher: RecordingWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(root)
    await model.expand(folder)
    let old = try #require(model.watchers[folder]?.receipt)

    model.collapse(folder)
    await model.expand(folder)
    let current = try #require(model.watchers[folder]?.receipt)
    #expect(old != current)

    model.watchEvent(.vanished, at: folder, expectedGeneration: model.generation, receipt: old)
    #expect(model.containsCurrentNode(note))
    #expect(model.watchers[folder]?.receipt == current)

    model.watchEvent(.vanished, at: folder, expectedGeneration: model.generation, receipt: current)
    #expect(!model.containsCurrentNode(note))
    #expect(model.watchers[folder] == nil)
}
