import Darwin
import Foundation
import LocalResourceAccess

/// Explicit, retained read authority for one export's relative images. A saved
/// document URL supplies metadata; it never creates this capability implicitly.
/// Opening uses existing process access and does not obtain a wider user grant.
public final class ExportResourceAccess: Sendable, Equatable {
    let directory: DirectoryLease

    /// Identifies the saved parent without granting any read access.
    /// Compare with the retained descriptor, never a second pathname lookup.
    public struct SourceDirectory: Sendable {
        private let device: Int64
        private let inode: UInt64

        public init?(observingParentOf document: URL?) {
            guard let document, document.isFileURL else { return nil }
            let path = document.deletingLastPathComponent().path
            var info = stat()
            guard !path.utf8.contains(0), fstatat(AT_FDCWD, path, &info, 0) == 0,
                  info.st_mode & S_IFMT == S_IFDIR else { return nil }
            device = Int64(info.st_dev)
            inode = UInt64(info.st_ino)
        }

        public func matches(_ access: ExportResourceAccess) -> Bool {
            let opened = access.directory.identity
            return device == opened.device && inode == opened.inode
        }
    }

    public init(openingDirectory url: URL) throws {
        guard url.isFileURL else { throw ResourceReadError.invalidReference }
        directory = try DirectoryLease(opening: url)
    }

    public static func == (lhs: ExportResourceAccess, rhs: ExportResourceAccess) -> Bool {
        lhs === rhs
    }
}
