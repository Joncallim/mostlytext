import Darwin
import Foundation

/// A directory link already traversed by the workspace index is an allowed
/// search input. Record the physical directory once, without keeping open
/// descriptors for every entry. Check the opened parent before reading.
package struct IndexedDirectoryIdentity: Hashable, Sendable {
    package struct Object: Hashable, Sendable {
        private let volume: dev_t
        private let file: ino_t
        private let birthSeconds: Int
        private let birthNanoseconds: Int

        fileprivate init?(descriptor: Int32) {
            var info = stat()
            guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
            volume = info.st_dev
            file = info.st_ino
            birthSeconds = info.st_birthtimespec.tv_sec
            birthNanoseconds = info.st_birthtimespec.tv_nsec
        }
    }

    package let object: Object
    private let physicalPath: String

    package init?(directory: URL) {
        var resolved = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard directory.isFileURL, realpath(directory.path, &resolved) != nil else { return nil }
        physicalPath = FileManager.default.string(withFileSystemRepresentation: resolved, length: Int(strlen(resolved)))
        guard let current = Self.openedIdentity(at: physicalPath) else { return nil }
        object = current
    }

    private static func openedIdentity(at path: String) -> Object? {
        let handle = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard handle >= 0 else { return nil }
        defer { _ = Darwin.close(handle) }
        return Object(descriptor: handle)
    }

    fileprivate static func stillSelected(_ root: FileStoreRootAuthority) -> Bool {
        guard let retained = Object(descriptor: root.descriptor) else { return false }
        return retained == openedIdentity(at: root.physicalRoot.path)
    }

    fileprivate func stillNames(_ parent: Int32) -> Bool {
        // A moved directory keeps its inode and creation date. A new link
        // back to it must not make the prior search generation current.
        object == Object(descriptor: parent) && object == Self.openedIdentity(at: physicalPath)
    }
}

extension FileStore {
    /// Read exactly the selected regular file under a retained workspace root.
    /// The index can predate a rename, a new link or a much larger file.
    /// Only the opened descriptor supplies bytes. Recheck that the same
    /// file is still named and unchanged before publishing any context.
    package func readSnapshot(
        from url: URL, under root: FileStoreRootAuthority,
        indexedParent: IndexedDirectoryIdentity? = nil, maximumBytes: Int
    ) throws -> FileSnapshot {
        let (data, revision) = try readFolderBytes(
            from: url, under: root, indexedParent: indexedParent, maximumBytes: maximumBytes, cancellable: true
        )
        let payload = try decode(data)
        return FileSnapshot(text: payload.text, encoding: payload.encoding, bom: payload.bom, revision: revision)
    }

    func verifyCurrentRevision(
        _ expected: FileRevision, at url: URL, under root: FileStoreRootAuthority?
    ) throws(FileStoreError) {
        let actual = try publicationRevision(from: url, under: root, maximumBytes: expected.fileSize)
        guard actual.isSameObjectAndContent(as: expected) else { throw .fileChangedDuringRead }
    }

    /// The exchange has already happened. An inconclusive read-back
    /// must not be reported as a skip or retried via an unrestricted URL.
    func verifyFolderPublication(
        at url: URL, under root: FileStoreRootAuthority, stage: FileStoreStage?, data: Data
    ) throws(FileStoreError) -> FileRevision {
        do {
            let installed = try publicationRevision(from: url, under: root, maximumBytes: data.count)
            guard let stage, installed.fileObjectID == stage.fileObjectID,
                  installed.fileSize == data.count, installed.sha256 == sha256(data)
            else { throw FileStoreError.fileChangedDuringRead }
            return installed
        } catch {
            throw .writeFailed(underlying: error)
        }
    }

    /// A conditional save must keep the same authority while checking the
    /// destination. Finish verification even if cancellation races a swap.
    private func publicationRevision(
        from url: URL, under root: FileStoreRootAuthority?, maximumBytes: Int
    ) throws(FileStoreError) -> FileRevision {
        guard let root else { return try readRevision(from: url) }
        do {
            return try readFolderBytes(
                from: url, under: root, indexedParent: nil, maximumBytes: maximumBytes, cancellable: false
            ).revision
        } catch {
            throw mapWriteError(error)
        }
    }

    private func readFolderBytes(
        from url: URL, under root: FileStoreRootAuthority,
        indexedParent: IndexedDirectoryIdentity?, maximumBytes: Int, cancellable: Bool
    ) throws -> (data: Data, revision: FileRevision) {
        let name = try root.relativePath(of: url)
        let file = try Self.openFile(name, root: root, indexedParent: indexedParent)
        defer { _ = Darwin.close(file) }

        var initial = stat()
        guard fstat(file, &initial) == 0, (initial.st_mode & S_IFMT) == S_IFREG,
              initial.st_size >= 0 else { throw FileStoreError.notRegularFile }
        guard initial.st_size <= maximumBytes else { throw FileStoreError.fileChangedDuringRead }
        if cancellable {
            try Task.checkCancellation()
        }
        let data = try readContents(of: file, count: Int(initial.st_size), cancellable: cancellable)
        let digest = sha256(data)
        let current = try metadata(at: url)
        let reopened = try Self.openFile(name, root: root, indexedParent: indexedParent)
        defer { _ = Darwin.close(reopened) }
        var latest = stat()
        guard fstat(reopened, &latest) == 0, Self.sameSnapshot(initial, latest),
              current.fileObjectID == .init(volume: String(latest.st_dev), file: String(latest.st_ino)),
              current.fileSize == data.count else { throw FileStoreError.fileChangedDuringRead }
        let revision = FileRevision(
            url: url.standardizedFileURL, modificationDate: current.modificationDate,
            fileSize: data.count, fileObjectID: current.fileObjectID, sha256: digest
        )
        return (data, revision)
    }

    private static func openFile(
        _ name: String, root: FileStoreRootAuthority, indexedParent: IndexedDirectoryIdentity?
    ) throws -> Int32 {
        guard IndexedDirectoryIdentity.stillSelected(root) else { throw FileStoreError.fileChangedDuringRead }
        // Split at the slash scalar even when the next scalar is a combining mark.
        let scalars = name.unicodeScalars
        let slash = scalars.lastIndex(of: "/")
        let parentName = slash.map { String(scalars[..<$0]) } ?? "."
        let leaf = slash.map { String(scalars[scalars.index(after: $0)...]) } ?? name
        let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK
        // Only search has a captured directory identity. Replacement reads
        // and writes always reject links in every component.
        let parentFlags = flags | O_DIRECTORY | (indexedParent == nil ? O_NOFOLLOW_ANY : 0)
        let parent = openat(root.descriptor, parentName, parentFlags)
        guard parent >= 0 else { throw FileStoreError.fileChangedDuringRead }
        defer { _ = Darwin.close(parent) }
        if let indexedParent, !indexedParent.stillNames(parent) {
            throw FileStoreError.fileChangedDuringRead
        }
        let file = openat(parent, leaf, flags | O_NOFOLLOW_ANY)
        guard file >= 0 else { throw FileStoreError.notRegularFile }
        return file
    }

    private static func sameSnapshot(_ first: stat, _ second: stat) -> Bool {
        first.st_dev == second.st_dev && first.st_ino == second.st_ino && first.st_size == second.st_size
            && first.st_mtimespec.tv_sec == second.st_mtimespec.tv_sec
            && first.st_mtimespec.tv_nsec == second.st_mtimespec.tv_nsec
            && first.st_ctimespec.tv_sec == second.st_ctimespec.tv_sec
            && first.st_ctimespec.tv_nsec == second.st_ctimespec.tv_nsec
    }

    private func readContents(of file: Int32, count: Int, cancellable: Bool) throws -> Data {
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            guard let base = bytes.baseAddress else { return }
            var read = 0
            while read < count {
                if cancellable {
                    try Task.checkCancellation()
                }
                let amount = Darwin.read(file, base.advanced(by: read), min(128 * 1024, count - read))
                if amount < 0, errno == EINTR {
                    continue
                }
                guard amount > 0 else { throw FileStoreError.fileChangedDuringRead }
                read += amount
            }
        }
        return data
    }
}
