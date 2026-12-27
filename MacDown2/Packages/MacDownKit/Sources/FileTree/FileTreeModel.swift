import Darwin
import Foundation
import Observation

enum DirectoryLoadState: Sendable {
    case notLoaded
    case loading
    case loaded([DirectoryEntry])
    case failed(String)
}

public struct FileTreeRootIdentity: Equatable, Sendable {
    let device: dev_t
    let inode: ino_t

    public init?(url: URL) {
        var info = stat()
        guard Darwin.fstatat(AT_FDCWD, url.path, &info, 0) == 0,
              info.st_mode & S_IFMT == S_IFDIR else { return nil }
        device = info.st_dev
        inode = info.st_ino
    }
}

@MainActor @Observable
public final class FileTreeModel {
    public internal(set) var root: URL? {
        willSet {
            if root != newValue {
                rootAccessWillChange?()
            }
        }
    }

    public internal(set) var availability: FolderAvailability = .noRoot
    public internal(set) var rows: [FileTreeRow] = []
    public var selectedURL: URL? {
        didSet {
            if oldValue != selectedURL, !reconcilingRows {
                revealRevision &+= 1
            }
        }
    }

    public var renamingURL: URL? {
        didSet {
            if oldValue != renamingURL, !reconcilingRows {
                revealRevision &+= 1
            }
        }
    }

    @ObservationIgnored var reconcilingRows = false
    /// Explicit navigation supersedes an in-flight reveal or root move.
    /// Clearing a vanished row during reconciliation preserves that intent.
    @ObservationIgnored public private(set) var revealRevision: UInt = 0
    public var pendingOpenURL: URL?
    public internal(set) var lastOperationError: FileTreeOperationError?
    public var watchedDirectoryCount: Int {
        watchers.count
    }

    public var rootAccessURL: URL? {
        rootAccessScope?.url
    }

    /// The selected directory still names the object the user opened. A
    /// reused path or retargeted symlink must not revive old search results.
    public var selectedRootIsCurrent: Bool {
        selectedRootIdentity != nil
    }

    public var selectedRootIdentity: FileTreeRootIdentity? {
        guard let root, let rootIdentity, let access = rootAccessURL,
              FileTreeRootIdentity(url: root) == rootIdentity,
              access == root || FileTreeRootIdentity(url: access) == rootIdentity else { return nil }
        return rootIdentity
    }

    let reader: any DirectoryReading
    let mutator: any FileSystemMutating
    let watcher: any DirectoryWatching
    public let preferences: FileTreePreferences
    let supportedExtensions: Set<String>
    var expanded: Set<URL> = []
    var children: [URL: DirectoryLoadState] = [:]
    var watchers: [URL: (receipt: UUID, handle: any DirectoryWatcherHandle)] = [:]
    var rescanTasks: [URL: Task<Void, Never>] = [:]
    var rootAccessScope: FolderAccessScope? {
        willSet {
            if rootAccessScope !== newValue {
                rootAccessWillChange?()
            }
        }
    }

    @ObservationIgnored private var rootAccessWillChange: (@MainActor () -> Void)?
    var generation: UInt = 0
    /// Keep the watcher generation intact so a corrected listing can be
    /// read. A drag or edit begun before the ambiguity cannot be resumed.
    @ObservationIgnored private(set) var listingEpoch: UInt = 0
    /// Captured when the folder is selected, before any asynchronous tree read.
    /// A later path replacement must not silently become the write root.
    @ObservationIgnored var rootPhysicalURL: URL?
    @ObservationIgnored var rootIdentity: FileTreeRootIdentity?
    var reloadTokens: [URL: UInt] = [:]
    var nextReloadToken: UInt = 0
    var rootIsTerminal = false
    var entriesByURL: [URL: DirectoryEntry] = [:]
    private var preferenceObserverID: UUID?
    @ObservationIgnored var isDisposed = false

    public init(
        reader: any DirectoryReading = FileSystemDirectoryReader(),
        mutator: any FileSystemMutating = FileSystemMutator(),
        watcher: any DirectoryWatching = FileSystemDirectoryWatching(),
        preferences: FileTreePreferences,
        supportedExtensions: Set<String>
    ) {
        self.reader = reader; self.mutator = mutator; self.watcher = watcher
        self.preferences = preferences
        self.supportedExtensions = Set(supportedExtensions.map { $0.lowercased() })
    }

    /// Runs before a root URL or its scope is replaced or torn down, including a same-path scope replacement.
    /// The callback must revoke old preview authority synchronously and must not mutate this model.
    public func setRootAccessWillChange(_ callback: (@MainActor () -> Void)?) {
        precondition(callback == nil || rootAccessWillChange == nil, "Root access observer already installed")
        rootAccessWillChange = callback
    }

    func notifyRootAccessWillChange() {
        rootAccessWillChange?()
    }

    public func setRoot(_ url: URL?, accessURL: URL? = nil) async {
        guard !isDisposed else { return }
        tearDown()
        root = url?.standardizedFileURL
        rootIsTerminal = false
        selectedURL = nil; renamingURL = nil; pendingOpenURL = nil; lastOperationError = nil
        children = [:]; expanded = []; entriesByURL = [:]
        guard let root else { availability = .noRoot; rows = []; return }
        rootAccessScope = FolderAccessScope(url: accessURL?.standardizedFileURL ?? root)
        rootPhysicalURL = root.resolvingSymlinksInPath().standardizedFileURL
        rootIdentity = FileTreeRootIdentity(url: root)
        let expectedGeneration = generation
        children[root] = .loading; availability = .loading; rows = []
        await reload(root, isRoot: true, expectedGeneration: expectedGeneration)
        if generation == expectedGeneration, self.root == root, case .loaded = children[root] {
            startWatching(root, expectedGeneration: expectedGeneration)
        }
    }

    public func expand(_ url: URL) async {
        let key = url.standardizedFileURL
        let expectedGeneration = generation
        guard let entry = findEntry(key), entry.isDirectory, !entry.isPackage else { return }
        expanded.insert(key)
        if case .failed? = children[key] {
            children[key] = .loading
        }
        if case .notLoaded? = children[key] {
            children[key] = .loading
        }
        if children[key] == nil {
            children[key] = .loading
        }
        rebuildRows()
        if case .loading = children[key] {
            await reload(key, expectedGeneration: expectedGeneration)
        }
        guard generation == expectedGeneration, expanded.contains(key) else { return }
        startWatching(key, expectedGeneration: expectedGeneration)
        rebuildRows()
    }

    public func collapse(_ url: URL) {
        let key = url.standardizedFileURL
        if expanded.remove(key) != nil {
            // Folding a parent also supersedes a reveal reading its child.
            revealRevision &+= 1
        }
        reloadTokens.removeValue(forKey: key)
        rescanTasks.removeValue(forKey: key)?.cancel()
        cancelWatcher(at: key)
        rebuildRows()
    }

    public func toggleExpansion(_ url: URL) async {
        if expanded.contains(url.standardizedFileURL) {
            collapse(url)
        } else {
            await expand(url)
        }
    }

    public func rescanExpandedDirectories() async {
        guard let root, !rootIsTerminal, !isDisposed else { return }
        let expectedGeneration = generation
        await reload(root, isRoot: true, expectedGeneration: expectedGeneration)
        if generation == expectedGeneration, case .loaded = children[root] {
            startWatching(root, expectedGeneration: expectedGeneration)
        }
        for url in expanded {
            guard generation == expectedGeneration else { return }
            guard expanded.contains(url) else { continue }
            await reload(url, expectedGeneration: expectedGeneration)
            if generation == expectedGeneration, expanded.contains(url), case .loaded = children[url] {
                startWatching(url, expectedGeneration: expectedGeneration)
            }
        }
    }

    public func tearDown() {
        generation &+= 1
        for task in rescanTasks.values {
            task.cancel()
        }
        rescanTasks = [:]
        for watcher in watchers.values {
            watcher.handle.cancel()
        }
        watchers = [:]
        rootAccessScope = nil
        rootPhysicalURL = nil
        rootIdentity = nil
        reloadTokens = [:]
    }

    public func rebuildForPreferencesChange() {
        rebuildRows()
    }

    public func recordOperationError(_ error: Error) {
        lastOperationError = error as? FileTreeOperationError ?? .underlying(error.localizedDescription)
    }

    /// Called after every successful file-tree mutation so dependents that cache
    /// the folder's contents (the workspace file index) can refresh.
    public var onDidMutate: (@MainActor () -> Void)?

    public func clearOperationError() {
        lastOperationError = nil
    }

    /// Capture before creating a task. Passing this to CRUD prevents a queued
    /// old-root task from mutating a replacement root, including A → B → A.
    public func beginOperation() -> FileTreeOperationContext {
        FileTreeOperationContext(root: root, generation: generation, listingEpoch: listingEpoch)
    }

    public func isCurrent(_ context: FileTreeOperationContext) -> Bool {
        operationIsCurrent(context)
    }

    public func startObservingPreferences() {
        guard preferenceObserverID == nil, !isDisposed else { return }
        preferenceObserverID = preferences.addObserver { [weak self] in
            self?.rebuildForPreferencesChange()
        }
    }

    public func dispose() {
        isDisposed = true
        tearDown()
        clearRows()
        if let preferenceObserverID {
            preferences.removeObserver(preferenceObserverID)
            self.preferenceObserverID = nil
        }
    }

    func reload(_ url: URL, isRoot: Bool = false, expectedGeneration: UInt) async {
        guard generation == expectedGeneration, !isDisposed, !rootIsTerminal else { return }
        let key = url.standardizedFileURL
        precondition(nextReloadToken < .max, "Reload token space exhausted")
        nextReloadToken += 1
        let reloadToken = nextReloadToken
        reloadTokens[key] = reloadToken
        do {
            let listed = try await contents(url)
            guard generation == expectedGeneration, reloadTokens[key] == reloadToken else { return }
            applyReload(listed, at: url)
        } catch {
            guard generation == expectedGeneration, reloadTokens[key] == reloadToken else { return }
            if error == .ambiguousListing {
                // Preserve the parent's watcher for retry. No loaded child
                // can be trusted to belong to the surviving spelling.
                listingEpoch += 1
                evictSubtree(url, keepingParent: true)
            }
            children[url] = .failed(error.localizedDescription)
            if isRoot {
                availability = .rootUnreadable(reason: error.localizedDescription)
                clearRows()
            } else {
                rebuildRows()
            }
        }
    }

    private func applyReload(_ listed: [DirectoryEntry], at url: URL, newlyExpanded: Bool = false) {
        let wasLoaded = children[url].map(isLoaded) ?? false
        let prior = loadedEntries(at: url)
        let diff = FileTreeDiff.diff(old: prior, new: listed)
        for removed in diff.removed where removed.isDirectory {
            evictSubtree(removed.url)
        }
        for changed in diff.changed where wasExpandable(changed, in: prior) {
            evictSubtree(changed.url)
        }
        children[url] = .loaded(listed)
        if newlyExpanded || !diff.isEmpty || !wasLoaded {
            rebuildRows()
        }
    }
}

public enum FileTreeRevealResult: Equatable, Sendable {
    case selected
    case unavailable
    case superseded
}

public extension FileTreeModel {
    @discardableResult
    func reveal(_ url: URL, shouldSelect: @MainActor () -> Bool = { true }) async -> Bool {
        await revealResult(url, shouldSelect: shouldSelect) == .selected
    }

    func revealResult(_ url: URL, shouldSelect: @MainActor () -> Bool) async -> FileTreeRevealResult {
        let target = url.standardizedFileURL
        let context = beginOperation()
        guard let root else { return .unavailable }
        let path = target.pathComponents
        let prefix = root.pathComponents
        guard path.count > prefix.count, path.starts(with: prefix) else { return .unavailable }
        guard shouldSelect() else { return .superseded }
        revealRevision &+= 1
        let revision = revealRevision
        func current() -> Bool {
            !Task.isCancelled && isCurrent(context) && revision == revealRevision && shouldSelect()
        }

        // URL equality alone can walk past a root without its directory marker.
        var parent = root
        for index in prefix.count ..< path.count {
            let child = index == path.count - 1 ? target : parent.appendingPathComponent(path[index], isDirectory: true)
            guard current(), await loadForReveal(child, in: parent, whileCurrent: current), current()
            else { return .superseded }
            guard findEntry(child) != nil else { return .unavailable }
            parent = child
        }
        selectedURL = target
        return .selected
    }

    /// Read speculatively. An abandoned reveal must neither leave a loading row
    /// nor cancel an independent expansion, rescan or watcher.
    private func loadForReveal(_ child: URL, in parent: URL, whileCurrent: () -> Bool) async -> Bool {
        if parent != root {
            guard let entry = findEntry(parent), entry.isDirectory, !entry.isPackage else { return true }
        }
        if parent == root || expanded.contains(parent) {
            if findEntry(child) != nil || loadedEntries(at: parent).contains(where: { $0.url == child }) {
                return true
            }
        }
        // A collapsed directory no longer has a watcher. Its cached children
        // may predate the file selected by a newer workspace index.
        let token = reloadTokens[parent]
        let listing = try? await contents(parent)
        guard whileCurrent(), reloadTokens[parent] == token,
              parent == root || findEntry(parent) != nil else { return false }
        guard let listing else { return true }
        // A successful read takes precedence over an older outstanding read.
        reloadTokens.removeValue(forKey: parent)
        let newlyExpanded = parent != root && expanded.insert(parent).inserted
        applyReload(listing, at: parent, newlyExpanded: newlyExpanded)
        guard whileCurrent() else { return false }
        startWatching(parent, expectedGeneration: generation)
        return true
    }
}
