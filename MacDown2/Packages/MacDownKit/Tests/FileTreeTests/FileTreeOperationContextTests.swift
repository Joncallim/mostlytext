@testable import FileTree
import Foundation
import Testing

@MainActor
@Test func createCallerReceivesStaleResultAfterRootReplacement() async throws {
    let oldRoot = temporaryDirectory()
    let newRoot = temporaryDirectory()
    defer {
        try? FileManager.default.removeItem(at: oldRoot)
        try? FileManager.default.removeItem(at: newRoot)
    }
    let mutator = SuspendedMutator(blocksMove: false)
    let model = FileTreeModel(
        reader: StaticReader(contents: [oldRoot: [], newRoot: []]),
        mutator: mutator,
        watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(oldRoot)
    let task = Task { try await model.createFile(in: oldRoot) }
    var started = false
    for _ in 0 ..< 1000 {
        if await mutator.gate.hasStarted() {
            started = true
            break
        }
        await Task.yield()
    }
    #expect(started)
    await model.setRoot(newRoot)
    await mutator.gate.open()
    let result = try await task.value

    #expect(!result.isCurrent)
    #expect(model.root == newRoot.standardizedFileURL)
}

@MainActor
@Test func deleteRecreateReexpandRejectsTheOlderReloadCompletion() async {
    let root = URL(fileURLWithPath: "/tmp/reload-epoch-root", isDirectory: true)
    let child = root.appendingPathComponent("child", isDirectory: true)
    let reader = ReorderedRecreationReader(root: root, child: child)
    let model = FileTreeModel(
        reader: reader,
        watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )

    await model.setRoot(root)
    let oldExpansion = Task { await model.expand(child) }
    await reader.waitForOlderReadStart()

    await model.rescanExpandedDirectories() // removes and evicts child
    await model.rescanExpandedDirectories() // recreates child at the same lexical URL

    let newExpansion = Task { await model.expand(child) }
    await newExpansion.value
    reader.releaseOlderRead()
    await oldExpansion.value

    #expect(model.rows.map(\.entry.name) == ["child", "fresh.md"])
}

@MainActor
@Test func queuedCreateContextRejectsBeforeStartAfterRootReplacement() async throws {
    let firstRoot = temporaryDirectory()
    let secondRoot = temporaryDirectory()
    defer {
        try? FileManager.default.removeItem(at: firstRoot)
        try? FileManager.default.removeItem(at: secondRoot)
    }
    let mutator = SuspendedMutator(blocksMove: false)
    let model = FileTreeModel(
        reader: StaticReader(contents: [firstRoot: [], secondRoot: []]),
        mutator: mutator,
        watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(firstRoot)
    let context = model.beginOperation()
    await model.setRoot(secondRoot)

    await #expect(throws: FileTreeOperationError.staleOperation) {
        try await model.createFile(in: firstRoot, context: context)
    }
    #expect(await !(mutator.gate.hasStarted()))
}

@MainActor
@Test func queuedMoveContextRejectsABARootReplacementBeforeStart() async throws {
    let firstRoot = temporaryDirectory()
    let secondRoot = temporaryDirectory()
    defer {
        try? FileManager.default.removeItem(at: firstRoot)
        try? FileManager.default.removeItem(at: secondRoot)
    }
    let source = firstRoot.appendingPathComponent("source")
    let destination = firstRoot.appendingPathComponent("destination", isDirectory: true)
    let mutator = SuspendedMutator(blocksMove: true)
    let model = FileTreeModel(
        reader: StaticReader(contents: [
            firstRoot: [file(source), directory(destination)],
            secondRoot: [],
            destination: [],
        ]),
        mutator: mutator,
        watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(firstRoot)
    let context = model.beginOperation()
    await model.setRoot(secondRoot)
    await model.setRoot(firstRoot)

    await #expect(throws: FileTreeOperationError.staleOperation) {
        try await model.move(source, intoDirectory: destination, context: context)
    }
    #expect(await !(mutator.gate.hasStarted()))
}

@MainActor
@Test func moveCallerReceivesStaleResultAfterRootReplacement() async throws {
    let oldRoot = temporaryDirectory()
    let newRoot = temporaryDirectory()
    defer {
        try? FileManager.default.removeItem(at: oldRoot)
        try? FileManager.default.removeItem(at: newRoot)
    }
    let source = oldRoot.appendingPathComponent("source", isDirectory: true)
    let destination = oldRoot.appendingPathComponent("destination", isDirectory: true)
    let mutator = SuspendedMutator(blocksMove: true)
    let model = FileTreeModel(
        reader: StaticReader(contents: [
            oldRoot: [file(source), directory(destination)],
            destination: [],
            newRoot: [],
        ]),
        mutator: mutator,
        watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(oldRoot)
    let task = Task { try await model.move(source, intoDirectory: destination) }
    var started = false
    for _ in 0 ..< 1000 {
        if await mutator.gate.hasStarted() {
            started = true
            break
        }
        await Task.yield()
    }
    #expect(started)
    await model.setRoot(newRoot)
    await mutator.gate.open()
    let result = try await task.value

    #expect(!result.isCurrent)
    #expect(model.root == newRoot.standardizedFileURL)
}

@MainActor
@Test func moveRejectsSymlinkedDescendantWithoutPartialMutation() async throws {
    let root = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appendingPathComponent("source", isDirectory: true)
    let child = source.appendingPathComponent("child", isDirectory: true)
    let link = root.appendingPathComponent("alias", isDirectory: true)
    let marker = source.appendingPathComponent("marker.md")
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    try Data("keep".utf8).write(to: marker)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: child)
    let model = FileTreeModel(
        watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )

    await model.setRoot(root)
    await #expect(throws: FileTreeOperationError.moveIntoOwnSubtree) {
        try await model.move(source, intoDirectory: link)
    }
    #expect(try Data(contentsOf: marker) == Data("keep".utf8))
    #expect(!FileManager.default.fileExists(atPath: child.appendingPathComponent("source").path))
}

@MainActor
@Test func aMoveStopsRefreshingItsOldRootAfterReplacement() async throws {
    let oldRoot = temporaryDirectory()
    let newRoot = temporaryDirectory()
    defer {
        try? FileManager.default.removeItem(at: oldRoot)
        try? FileManager.default.removeItem(at: newRoot)
    }
    let source = oldRoot.appendingPathComponent("source.md")
    let destination = oldRoot.appendingPathComponent("destination", isDirectory: true)
    let moved = destination.appendingPathComponent("source.md")
    try Data("authored\n".utf8).write(to: source)
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)

    let reader = MoveRefreshReader(oldRoot: oldRoot)
    let model = FileTreeModel(
        reader: reader,
        watcher: TestWatching(),
        preferences: FileTreePreferences(store: MemoryPreferenceStore()),
        supportedExtensions: ["md"]
    )
    await model.setRoot(oldRoot)
    let move = Task {
        defer { reader.firstRefresh.continuation.finish() }
        return try await model.move(source, intoDirectory: destination)
    }
    var starts = reader.firstRefresh.stream.makeAsyncIterator()
    let started: Void? = await starts.next()
    defer { reader.resumeRefresh.signal() }
    try #require(started != nil)

    await model.setRoot(newRoot)
    reader.resumeRefresh.signal()
    let result = try await move.value

    #expect(!result.isCurrent)
    #expect(result.url.path == moved.path)
    #expect(try Data(contentsOf: moved) == Data("authored\n".utf8))
    #expect(reader.readCount(for: destination) == 1)
    #expect(model.root == newRoot.standardizedFileURL)
}

private final class MoveRefreshReader: DirectoryReading, @unchecked Sendable {
    let firstRefresh = AsyncStream<Void>.makeStream()
    let resumeRefresh = DispatchSemaphore(value: 0)
    private let oldRoot: URL
    private let lock = NSLock()
    private var reads: [URL: Int] = [:]

    init(oldRoot: URL) {
        self.oldRoot = oldRoot.standardizedFileURL
    }

    func readCount(for url: URL) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return reads[url.standardizedFileURL, default: 0]
    }

    func contents(of url: URL) throws -> [DirectoryEntry] {
        let key = url.standardizedFileURL
        lock.lock()
        reads[key, default: 0] += 1
        let count = reads[key, default: 0]
        lock.unlock()
        // Hold the refresh only after the source has actually moved.
        // Validation can read this directory before publication.
        if key == oldRoot, count > 1,
           !FileManager.default.fileExists(atPath: oldRoot.appendingPathComponent("source.md").path) {
            firstRefresh.continuation.yield(())
            guard resumeRefresh.wait(timeout: .now() + 10) == .success else {
                throw CocoaError(.fileReadUnknown)
            }
        }
        return try FileSystemDirectoryReader().contents(of: key)
    }
}
