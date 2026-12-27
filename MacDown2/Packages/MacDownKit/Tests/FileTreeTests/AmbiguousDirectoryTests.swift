@testable import FileTree
import Foundation
import Testing

private final class ChangingListing: DirectoryReading, @unchecked Sendable {
    let root: URL
    let item: URL
    let isFolder: Bool
    private let lock = NSLock()
    let heldRead: BlockingReader?
    private var rootReads = 0
    private var visits = 0
    var childReads: Int {
        lock.withLock { visits }
    }

    init(root: URL, isFolder: Bool, heldRead: BlockingReader? = nil) {
        self.heldRead = heldRead
        self.root = root.standardizedFileURL
        self.isFolder = isFolder
        item = root.appendingPathComponent("é.md", isDirectory: isFolder)
    }

    func contents(of url: URL) throws -> [DirectoryEntry] {
        if let heldRead, url.standardizedFileURL == heldRead.blockedURL {
            return try heldRead.contents(of: url)
        }
        return lock.withLock {
            guard url.standardizedFileURL == root else {
                guard url.standardizedFileURL == item else { return [] }
                visits += 1
                return [file(item.appendingPathComponent(visits == 1 ? "old.md" : "fresh.md"))]
            }
            rootReads += 1
            let spellings = ["é.md", "e\u{301}.md"]
            // When a destination read is held, the drag has just rechecked its source.
            let rejectAt = heldRead == nil ? 2 : 3
            let names = switch rootReads {
            case ..<rejectAt: [spellings[0]]
            case rejectAt: spellings
            default: [spellings[1]]
            }
            return names.map {
                DirectoryEntry(normalizedLexicalParent: root, name: $0, isDirectory: isFolder,
                               isHidden: false, isPackage: false, isSymbolicLink: false)
            }
        }
    }
}

@MainActor
struct AmbiguousDirectoryTests {
    @Test func failedParentReadRetiresCachedChildrenBeforeANameCanBeReused() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let reader = ChangingListing(root: root, isFolder: true)
        let model = FileTreeModel(
            reader: reader, watcher: TestWatching(),
            preferences: FileTreePreferences(store: MemoryPreferenceStore()), supportedExtensions: ["md"]
        )
        defer { model.dispose() }
        await model.setRoot(root)
        await model.expand(reader.item)
        try #require(model.rows.contains { $0.entry.name == "old.md" })
        await model.rescanExpandedDirectories()
        #expect(reader.childReads == 1)
        #expect(model.rows.isEmpty)
        #expect(!model.expanded.contains(reader.item))
        #expect(model.watchers[reader.item] == nil)
        #expect(model.children[reader.item] == nil)
        await model.reload(root, isRoot: true, expectedGeneration: model.generation)
        #expect(model.rows.count == 1)
        #expect(!model.rows.contains { $0.entry.name == "old.md" })
        await model.expand(reader.item)
        #expect(model.rows.contains { $0.entry.name == "fresh.md" })
    }

    @Test func ambiguousRescanInvalidatesAnAlreadyCheckedMove() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = root.appendingPathComponent("destination", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let held = BlockingReader(blockedURL: destination, blockFirstReadOnly: true)
        defer { held.release.signal() }
        let reader = ChangingListing(root: root, isFolder: false, heldRead: held)
        let original = Data("draft".utf8)
        try original.write(to: reader.item)
        let model = FileTreeModel(
            reader: reader, watcher: TestWatching(),
            preferences: FileTreePreferences(store: MemoryPreferenceStore()), supportedExtensions: ["md"]
        )
        defer { model.dispose() }
        await model.setRoot(root)
        let intent = model.beginOperation()
        let move = Task { try await model.move(reader.item, intoDirectory: destination, context: intent) }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while !held.didStart, clock.now < deadline {
            await Task.yield()
        }
        try #require(held.didStart)
        await model.rescanExpandedDirectories()
        guard case .rootUnreadable = model.availability else {
            Issue.record("Expected the ambiguous listing to block the selected root")
            return
        }
        #expect(!model.isCurrent(intent))
        await model.rescanExpandedDirectories()
        #expect(!model.isCurrent(intent))
        #expect(model.isCurrent(model.beginOperation()))
        #expect(model.watchers[root.standardizedFileURL] != nil)
        held.release.signal()
        await #expect(throws: FileTreeOperationError.staleOperation) { try await move.value }
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("é.md").path))
        #expect(try Data(contentsOf: reader.item) == original)
    }

    @Test func movingFromANewlyAmbiguousSourceDirectoryPreservesBothPaths() async throws {
        let root = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let reader = ChangingListing(root: root, isFolder: false)
        let destination = root.appendingPathComponent("destination", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let original = Data("original".utf8)
        try original.write(to: reader.item)
        let model = FileTreeModel(
            reader: reader, watcher: TestWatching(),
            preferences: FileTreePreferences(store: MemoryPreferenceStore()), supportedExtensions: ["md"]
        )
        defer { model.dispose() }
        await model.setRoot(root)
        try #require(model.rows.first?.entry.url == reader.item)
        await #expect(throws: FileTreeOperationError.self) {
            try await model.move(reader.item, intoDirectory: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("é.md").path))
        #expect(try Data(contentsOf: reader.item) == original)
    }
}
