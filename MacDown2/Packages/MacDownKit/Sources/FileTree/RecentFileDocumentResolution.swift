import Darwin
import FileCore
import Foundation

/// A transient comparison with the same device and inode used in FileStore
/// revisions. This holds no access grant and never reads file contents.
public struct SelectedFileIdentity: Sendable, Equatable {
    public let fileObjectID: PhysicalFileIdentity.FileObjectID
    private let createdSeconds: Int
    private let createdNanoseconds: Int

    public init?(url: URL) {
        var info = stat()
        guard url.isFileURL, stat(url.path, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { return nil }
        fileObjectID = .init(volume: String(info.st_dev), file: String(info.st_ino))
        createdSeconds = info.st_birthtimespec.tv_sec
        createdNanoseconds = info.st_birthtimespec.tv_nsec
    }
}

public struct RecentFileDocumentResolution: Sendable, Equatable {
    /// The lexical path the user opened, retained as the display label.
    public let lexicalURL: URL
    /// The physical target whose bookmark grants security-scoped access.
    public let accessURL: URL
    private let selected: SelectedFileIdentity
    public var fileObjectID: PhysicalFileIdentity.FileObjectID {
        selected.fileObjectID
    }

    init?(lexicalURL: URL, accessURL: URL, expectedInode: UInt64) {
        guard let selected = SelectedFileIdentity(url: accessURL),
              UInt64(selected.fileObjectID.file) == expectedInode else { return nil }
        self.lexicalURL = lexicalURL
        self.accessURL = accessURL
        self.selected = selected
        guard isCurrent else { return nil }
    }

    public var isCurrent: Bool {
        SelectedFileIdentity(url: lexicalURL) == selected
    }
}
