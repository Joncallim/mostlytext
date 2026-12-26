@testable import FileTree
import Foundation
import Testing

@MainActor
@Test func suspendedRevealCannotSelectAPathRepublishedByAReplacementRoot() async {
    let firstRoot = URL(fileURLWithPath: "/tmp/reveal-root", isDirectory: true)
    let otherRoot = URL(fileURLWithPath: "/tmp/reveal-other", isDirectory: true)
    let child = firstRoot.appendingPathComponent("nested", isDirectory: true)
    let target = child.appendingPathComponent("draft.md")
    let reader = BlockingReader(
        blockedURL: child,
        contentsByURL: [firstRoot: [directory(child)], child: [file(target)]],
        blockFirstReadOnly: true
    )
    let model = FileTreeModel(
        reader: reader, watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(firstRoot)

    let olderReveal = Task { await model.reveal(target) }
    for _ in 0 ..< 1000 where !reader.didStart {
        await Task.yield()
    }
    guard reader.didStart else {
        reader.release.signal()
        _ = await olderReveal.value
        Issue.record("the controlled old-root read did not start")
        return
    }
    await model.setRoot(otherRoot)
    await model.setRoot(firstRoot)
    await model.expand(child)
    #expect(model.rows.contains(where: { $0.entry.url == target }), "control: the new root published this path")
    #expect(model.selectedURL == nil)

    reader.release.signal()
    #expect(await olderReveal.value == false)
    #expect(model.selectedURL == nil)
}

@MainActor
@Test(arguments: [false, true])
func suspendedRevealChecksCallerAuthorityBeforeSelecting(userExpands: Bool) async {
    let root = URL(fileURLWithPath: "/tmp/reveal-admission", isDirectory: true)
    let child = root.appendingPathComponent("nested", isDirectory: true)
    let target = child.appendingPathComponent("draft.md")
    let reader = BlockingReader(
        blockedURL: child,
        contentsByURL: [root: [directory(child)], child: [file(target)]],
        blockFirstReadOnly: true
    )
    let model = FileTreeModel(
        reader: reader, watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(root)

    var maySelect = true
    let reveal = Task { await model.reveal(target, shouldSelect: { maySelect }) }
    for _ in 0 ..< 1000 where !reader.didStart {
        await Task.yield()
    }
    guard reader.didStart else {
        reader.release.signal()
        _ = await reveal.value
        Issue.record("the controlled directory read did not start")
        return
    }
    maySelect = false
    if userExpands {
        await model.expand(child)
        #expect(model.containsCurrentNode(target))
    }
    reader.release.signal()
    #expect(await reveal.value == false)
    #expect(model.selectedURL == nil)
    #expect(model.containsCurrentNode(target) == userExpands)
    #expect(model.watchedDirectoryCount == (userExpands ? 2 : 1))
    model.dispose()
}

@MainActor
@Test func expiredRevealDoesNotLoadAnUnopenedDirectory() async {
    let root = URL(fileURLWithPath: "/tmp/reveal-cancelled", isDirectory: true)
    let child = root.appendingPathComponent("nested", isDirectory: true)
    let target = child.appendingPathComponent("draft.md")
    let model = FileTreeModel(
        reader: StaticReader(contents: [root: [directory(child)], child: [file(target)]]),
        watcher: TestWatching(), preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    defer { model.dispose() }
    await model.setRoot(root)
    let initial = model.watchedDirectoryCount
    #expect(await !model.reveal(target, shouldSelect: { false }))
    #expect(!model.containsCurrentNode(target))
    #expect(model.watchedDirectoryCount == initial)
    #expect(model.selectedURL == nil)
}

@MainActor
@Test(arguments: [false, true])
func aNewerSelectionOwnsTheTreeAfterAnIntermediateDirectoryRead(collapse: Bool) async {
    let root = URL(fileURLWithPath: "/tmp/reveal-selection", isDirectory: true)
    let outer = root.appendingPathComponent("outer", isDirectory: true)
    let inner = outer.appendingPathComponent("inner", isDirectory: true)
    let selected = root.appendingPathComponent("choice.md")
    let target = inner.appendingPathComponent("draft.md")
    let reader = BlockingReader(
        blockedURL: collapse ? inner : outer,
        contentsByURL: [root: [directory(outer), file(selected)], outer: [directory(inner)], inner: [file(target)]]
    )
    let model = FileTreeModel(
        reader: reader, watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()), supportedExtensions: ["md"]
    )
    defer { model.dispose() }
    await model.setRoot(root)
    if collapse {
        await model.expand(outer)
        #expect(model.containsCurrentNode(inner))
    }
    let reveal = Task { await model.revealResult(target, shouldSelect: { true }) }
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(5)
    while !reader.didStart, clock.now < deadline {
        try? await Task.sleep(for: .milliseconds(1))
    }
    guard reader.didStart else {
        reader.release.signal()
        _ = await reveal.value
        Issue.record("The directory read never reached the barrier")
        return
    }
    if collapse {
        model.collapse(outer)
    } else {
        model.selectedURL = selected
        model.selectedURL = nil
    }
    reader.release.signal()
    #expect(await reveal.value == .superseded)
    #expect(model.selectedURL == nil)
    #expect(!model.containsCurrentNode(target))
    #expect(!model.containsCurrentNode(inner))
    #expect(model.watchedDirectoryCount == 1)
    #expect(!model.expanded.contains(outer))
    #expect(!model.expanded.contains(inner))
}

@MainActor
@Test func aFileCreatedWhileTheFolderWasCollapsedIsSelectableOnFirstReveal() async throws {
    let root = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let child = root.appendingPathComponent("Nested", isDirectory: true)
    let target = child.appendingPathComponent("Maple.md")
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
    let model = FileTreeModel(
        watcher: TestWatching(), preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    defer { model.dispose() }
    await model.setRoot(root)
    await model.expand(child)
    model.collapse(child)
    #expect(model.watchedDirectoryCount == 1)
    try Data("new".utf8).write(to: target)
    #expect(await model.reveal(target))
    #expect(model.visibleSelection == target)
    #expect(model.watchedDirectoryCount == 2)
    await model.rescanExpandedDirectories()
    #expect(model.visibleSelection == target)
    let hidden = child.appendingPathComponent(".private.md")
    try Data("hidden".utf8).write(to: hidden)
    #expect(await model.revealResult(hidden, shouldSelect: { true }) == .unavailable)
    #expect(model.visibleSelection == target)
    #expect(!model.containsCurrentNode(hidden))
}

@MainActor
@Test func clearingARenamedRowDuringRevealDoesNotOverrideTheNewSelection() async throws {
    let root = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let old = root.appendingPathComponent("Old.md")
    let new = root.appendingPathComponent("New.md")
    try Data("same file".utf8).write(to: old)
    let model = FileTreeModel(
        watcher: TestWatching(), preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    defer { model.dispose() }
    await model.setRoot(root)
    model.selectedURL = old
    model.renamingURL = old
    #expect(model.visibleSelection == old)
    try FileManager.default.moveItem(at: old, to: new)
    #expect(await model.revealResult(new, shouldSelect: { true }) == .selected)
    #expect(!model.containsCurrentNode(old))
    #expect(model.renamingURL == nil)
    #expect(model.visibleSelection == new)
}

@MainActor
@Test func revealingUnderARootWithoutATrailingSlashStopsAtThatRoot() async {
    let root = URL(fileURLWithPath: "/tmp/reveal-no-slash", isDirectory: false)
    let folder = root.appendingPathComponent("folder", isDirectory: true)
    let target = folder.appendingPathComponent("draft.md")
    let model = FileTreeModel(
        reader: StaticReader(contents: [root: [directory(folder)], folder: [file(target)]]),
        watcher: TestWatching(), preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    defer { model.dispose() }
    await model.setRoot(root)
    #expect(await model.reveal(target))
    #expect(model.visibleSelection == target)
    #expect(model.watchedDirectoryCount == 2)
}
