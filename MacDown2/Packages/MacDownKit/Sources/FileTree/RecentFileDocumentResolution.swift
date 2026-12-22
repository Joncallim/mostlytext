import Darwin
import FileCore
import Foundation

public struct RecentFileDocumentResolution: Sendable, Equatable {
    /// The lexical path the user opened, retained as the display label.
    public let lexicalURL: URL
    /// The physical target whose bookmark grants security-scoped access.
    public let accessURL: URL

    /// The in-session device and inode as recorded by FileStore. A matching
    /// path alone cannot identify a queued open or the revision it read.
    public let fileObjectID: PhysicalFileIdentity.FileObjectID
    private let createdSeconds: Int
    private let createdNanoseconds: Int

    init?(lexicalURL: URL, accessURL: URL, expectedInode: UInt64) {
        var info = stat()
        guard stat(accessURL.path, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              UInt64(info.st_ino) == expectedInode else { return nil }
        self.lexicalURL = lexicalURL
        self.accessURL = accessURL
        fileObjectID = .init(volume: String(info.st_dev), file: String(info.st_ino))
        createdSeconds = info.st_birthtimespec.tv_sec
        createdNanoseconds = info.st_birthtimespec.tv_nsec
        guard isCurrent else { return nil }
    }

    public var isCurrent: Bool {
        var info = stat()
        guard stat(lexicalURL.path, &info) == 0 else { return false }
        return info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG)
            && String(info.st_dev) == fileObjectID.volume && String(info.st_ino) == fileObjectID.file
            && info.st_birthtimespec.tv_sec == createdSeconds && info.st_birthtimespec.tv_nsec == createdNanoseconds
    }
}
