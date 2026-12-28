import Darwin
import Foundation

/// Only an unchanged file in the original managed directory may be
/// identified for review. The caller decides whether the installation
/// has been published before showing any path.
public struct RejectedInstallationTheme: Error, Sendable {
    public let url: URL
    fileprivate let device: dev_t
    fileprivate let inode: ino_t
    fileprivate let fingerprint: ThemeFileFingerprint

    public var currentURL: URL? {
        guard let directory = try? ThemeDirectory(url: url.deletingLastPathComponent()),
              directory.device == device, directory.inode == inode,
              let input = try? directory.installationInput(url.lastPathComponent),
              input.fingerprint == fingerprint,
              (try? directory.checkRoot()) != nil else { return nil }
        return url
    }
}

public extension ThemeCatalogStore {
    /// Use the same managed filenames and limit during pre-copy inspection and catalog discovery.
    nonisolated static func validateInstallationCapacity(_ names: [String]) throws {
        guard names.lazy.compactMap(ThemeDirectory.managedIdentifier).count <= ThemeCatalogSnapshot.maximumCustomThemes
        else { throw ThemeCatalogError.catalogFull }
    }

    enum InstallationContext: Sendable {
        case migration
        /// Both the completed installation and its managed paths have been acknowledged.
        case establishedCatalog
    }

    /// Admission is read-only. An absent optional directory is fine. A link,
    /// unreadable directory or unsafe file is not equivalent to missing data.
    /// Include unversioned .json files that ordinary UUID discovery ignores.
    nonisolated static func validateInstallationThemes(in url: URL, context: InstallationContext = .migration) throws {
        guard let directory = try installedDirectoryIfPresent(at: url) else { return }
        var names: [String] = []
        let identifiers = try directory.identifiers { name in
            guard !name.isEmpty else { throw ThemeStorageError.unsafeFile }
            if name.hasSuffix(".json") {
                names.append(name)
            }
        }
        let managed = Set(identifiers.map(ThemeDirectory.name(for:)))
        for name in names {
            let input = try directory.installationInput(name)
            do {
                guard let bytes = input.bytes else { throw ThemeFileError.fileTooLarge }
                _ = try ThemeFile.decode(bytes)
            } catch let problem as ThemeFileError {
                try directory.checkRoot()
                // The ordinary catalog diagnoses and omits this entry. No broken
                // bytes become a theme, a replacement, or a migration input.
                if context == .establishedCatalog, managed.contains(name), let bytes = input.bytes,
                   ThemeFileValidation.isDamagedCatalogEntry(bytes, problem: problem) {
                    continue
                }
                throw RejectedInstallationTheme(url: url.appendingPathComponent(name, isDirectory: false),
                                                device: directory.device, inode: directory.inode,
                                                fingerprint: input.fingerprint)
            }
        }
        try directory.checkRoot()
    }
}

private extension ThemeDirectory {
    func installationInput(_ name: String) throws -> (bytes: Data?, fingerprint: ThemeFileFingerprint) {
        do {
            let stored = try read(name)
            return (stored.bytes, stored.fingerprint)
        } catch ThemeStorageError.fileTooLarge {
            // Do not read an over-limit payload even to provide a Finder
            // action. Match its identity, length and change times instead.
            var info = stat()
            guard fstatat(descriptor, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_uid == geteuid(),
                  info.st_size > ThemeFile.maximumFileBytes else { throw ThemeStorageError.changedDuringRead }
            return (nil, fingerprint(info, bytes: Data()))
        }
    }
}
