import Darwin
import Foundation

/// A Save As choice captured by the panel before it resumes its caller.
/// Only filesystem metadata is read here. The full revision is still read
/// off the main actor and is required for a conditional replacement.
public struct SaveAsDestination: Sendable, Equatable {
    public let url: URL
    private let selected: URL
    private let parent: Identity
    private let leaf: Leaf?

    private struct Identity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t

        init(_ status: stat) {
            device = status.st_dev
            inode = status.st_ino
        }
    }

    private struct Leaf: Equatable, Sendable {
        let identity: Identity
        let size: off_t
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let changedSeconds: Int
        let changedNanoseconds: Int

        init(_ status: stat) {
            identity = Identity(status)
            size = status.st_size
            modifiedSeconds = status.st_mtimespec.tv_sec
            modifiedNanoseconds = status.st_mtimespec.tv_nsec
            changedSeconds = status.st_ctimespec.tv_sec
            changedNanoseconds = status.st_ctimespec.tv_nsec
        }
    }

    /// Return a failure for an unreadable selection. Only a cancelled
    /// panel may discard the decision without reporting an error.
    public static func capture(_ url: URL) -> Result<Self, FileStoreError> {
        do {
            return try .success(Self(capturing: url))
        } catch {
            return .failure(error)
        }
    }

    private init(capturing choice: URL) throws(FileStoreError) {
        guard choice.isFileURL else { throw .invalidURL }
        selected = choice
        url = choice.resolvingFinalSymlink()
        let directory = open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard directory >= 0 else { throw Self.inspectionError() }
        defer { _ = Darwin.close(directory) }
        var status = stat()
        guard fstat(directory, &status) == 0 else { throw Self.inspectionError() }
        parent = Identity(status)
        leaf = try Self.readLeaf(url.lastPathComponent, in: directory)
    }

    private static func readLeaf(_ name: String, in descriptor: Int32) throws(FileStoreError) -> Leaf? {
        var status = stat()
        guard fstatat(descriptor, name, &status, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT {
                return nil
            }
            throw inspectionError()
        }
        guard status.st_mode & S_IFMT == S_IFREG else { throw .notRegularFile }
        return Leaf(status)
    }

    private static func inspectionError() -> FileStoreError {
        FileStore().mapReadError(POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO))
    }

    private func checkCurrent() throws(FileStoreError) {
        let current = try Self(capturing: selected)
        guard current.url.path.utf8.elementsEqual(url.path.utf8), current == self else {
            throw .fileChangedDuringRead
        }
    }

    /// Bind the later hash to the object the user actually approved, without
    /// replacing a stronger in-memory expectation for the open document.
    package func baseline(for document: FileDocument) throws(FileStoreError) -> DestinationBaseline {
        try checkCurrent()
        let baseline = try document.saveAsBaseline(for: url)
        try checkCurrent()
        switch (leaf, baseline) {
        case (nil, .absent):
            return .authorized(self, revision: nil)
        case let (leaf?, .revision(revision)):
            guard revision.fileObjectID?.volume == String(leaf.identity.device),
                  revision.fileObjectID?.file == String(leaf.identity.inode) else {
                throw .fileChangedDuringRead
            }
            return .authorized(self, revision: revision)
        default:
            throw .fileChangedDuringRead
        }
    }

    func validate(_ destination: URL, openedParent: Int32? = nil) throws(FileStoreError) {
        guard destination.standardizedFileURL.path.utf8.elementsEqual(url.path.utf8) else {
            throw .fileChangedDuringRead
        }
        if let openedParent {
            var status = stat()
            guard fstat(openedParent, &status) == 0, Identity(status) == parent else {
                throw .fileChangedDuringRead
            }
        }
        try checkCurrent()
    }
}
