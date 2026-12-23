import Darwin
import Foundation

extension FileStore {
    /// A name can change owners and change back while a copy is underway.
    /// Bind the bytes to the opened regular file, then check both that object
    /// and the path. Test callbacks bracket only the actual copy.
    func readStableBytes(
        from url: URL, beforeCopy: () throws -> Void = {}, afterCopy: () throws -> Void = {}
    ) throws(FileStoreError) -> (data: Data, revision: FileRevision) {
        guard url.isFileURL else { throw .invalidURL }

        for attempt in 0 ..< 2 {
            do {
                let before = try metadata(at: url)
                let file = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                guard file >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                defer { _ = Darwin.close(file) }

                let initial = try Self.snapshotStatus(of: file)
                guard initial.st_mode & S_IFMT == S_IFREG, initial.st_size >= 0
                else { throw FileStoreError.notRegularFile }
                let identity = PhysicalFileIdentity.FileObjectID(
                    volume: String(initial.st_dev), file: String(initial.st_ino)
                )
                guard before.fileObjectID == identity, before.fileSize == initial.st_size else {
                    throw FileStoreError.fileChangedDuringRead
                }
                try beforeCopy()
                let data = try readContents(of: file, count: before.fileSize, cancellable: false)
                try afterCopy()

                let after = try metadata(at: url)
                let final = try Self.snapshotStatus(of: file)
                guard Self.sameSnapshot(initial, final), before == after else {
                    throw FileStoreError.fileChangedDuringRead
                }
                let revision = FileRevision(
                    url: url.standardizedFileURL, modificationDate: after.modificationDate,
                    fileSize: data.count, fileObjectID: identity, sha256: sha256(data)
                )
                return (data, revision)
            } catch FileStoreError.fileChangedDuringRead where attempt == 0 {
                continue
            } catch let error as FileStoreError {
                throw error
            } catch {
                throw mapReadError(error)
            }
        }
        throw .fileChangedDuringRead
    }

    private static func snapshotStatus(of file: Int32) throws -> stat {
        var status = stat()
        guard fstat(file, &status) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return status
    }

    static func sameSnapshot(_ first: stat, _ second: stat) -> Bool {
        first.st_dev == second.st_dev && first.st_ino == second.st_ino && first.st_size == second.st_size
            && first.st_mtimespec.tv_sec == second.st_mtimespec.tv_sec
            && first.st_mtimespec.tv_nsec == second.st_mtimespec.tv_nsec
            && first.st_ctimespec.tv_sec == second.st_ctimespec.tv_sec
            && first.st_ctimespec.tv_nsec == second.st_ctimespec.tv_nsec
    }

    func readContents(of file: Int32, count: Int, cancellable: Bool) throws -> Data {
        var data = Data(count: count)
        try data.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) in
            guard let base = bytes.baseAddress else { return }
            var read = 0
            while read < count {
                if cancellable {
                    try Task.checkCancellation()
                }
                let amount = Darwin.read(file, base.advanced(by: read), min(128 * 1024, count - read))
                if amount < 0 {
                    let code = POSIXErrorCode(rawValue: errno) ?? .EIO
                    if code == .EINTR {
                        continue
                    }
                    throw POSIXError(code)
                }
                guard amount > 0 else { throw FileStoreError.fileChangedDuringRead }
                read += amount
            }
        }
        return data
    }
}
