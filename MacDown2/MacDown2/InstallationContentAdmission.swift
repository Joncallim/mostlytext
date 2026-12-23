import AppSettings
import Darwin
import EditorCore
import FileCore
import FileTree
import Foundation
import Themes
import Workspace

@MainActor
enum InstallationContentAdmission {
    static func validate(_ locations: ApplicationStorageLocations, preferences: InstallationPreferences) throws {
        let application = try InstallationPreferences.decode(preferences.application) ?? [:]
        let workspace = try InstallationPreferences.decode(preferences.workspace) ?? [:]
        guard try UserDefaultsAppSettingsStore.admitsInstallationPreferences(preferences.application),
              UserDefaultsThemePreferenceStore.admitsInstallationPreferences(application),
              FileTreeInstallationAdmission.admits(application),
              WorkspaceStateStore.admitsInstallationPreferences(workspace),
              WorkspaceSessionStore(fileURL: locations.session).inspectSession().permitsPublication else {
            throw LegacyMigrationFailure.invalidRecord
        }
        let fence = locations.recovery.appendingPathComponent("recovery-fences.json")
        if FileManager.default.fileExists(atPath: fence.path) {
            guard try RecoveryBuffer.admitsInstallationLedger(Data(contentsOf: fence)) else {
                throw LegacyMigrationFailure.invalidRecord
            }
        }
        switch SnippetStore(fileURL: locations.snippets).load() {
        case .missing: break
        case let .loaded(library):
            guard library.skippedCount == 0 else { throw LegacyMigrationFailure.invalidRecord }
        case .unreadable, .unsupportedVersion: throw LegacyMigrationFailure.invalidRecord
        }
        if FileManager.default.fileExists(atPath: locations.themes.path) {
            for url in try FileManager.default.contentsOfDirectory(at: locations.themes,
                                                                   includingPropertiesForKeys: [.isRegularFileKey])
                where url.pathExtension == "json" {
                try RejectedInstallationTheme.validate(url)
            }
        }
    }
}

/// Only a stable, ordinary file that failed theme validation can be
/// identified for review. Finder selects it, the app never moves it.
struct RejectedInstallationTheme: Error {
    let url: URL
    private let identity: Identity

    private struct Identity: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let seconds: time_t
        let nanoseconds: Int

        init(_ file: Int32) throws {
            var info = stat()
            guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_uid == geteuid(), info.st_nlink == 1, info.st_size >= 0 else {
                throw LegacyMigrationFailure.unsafeStorage
            }
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            seconds = info.st_ctimespec.tv_sec
            nanoseconds = info.st_ctimespec.tv_nsec
        }
    }

    private static func openTheme(_ url: URL) throws -> FileHandle {
        let file = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard file >= 0 else { throw LegacyMigrationFailure.unsafeStorage }
        return FileHandle(fileDescriptor: file, closeOnDealloc: true)
    }

    static func validate(_ url: URL) throws {
        let handle = try openTheme(url)
        defer { try? handle.close() }
        let before = try Identity(handle.fileDescriptor)
        guard before.size <= ThemeFile.maximumFileBytes else {
            throw RejectedInstallationTheme(url: url, identity: before)
        }
        let bytes = try handle.read(upToCount: ThemeFile.maximumFileBytes + 1) ?? Data()
        guard try before == Identity(handle.fileDescriptor), bytes.count == before.size else {
            throw LegacyMigrationFailure.unsafeStorage
        }
        do {
            _ = try ThemeFile.decode(bytes)
        } catch is ThemeFileError {
            throw RejectedInstallationTheme(url: url, identity: before)
        }
    }

    var currentURL: URL? {
        guard let handle = try? Self.openTheme(url) else { return nil }
        defer { try? handle.close() }
        return (try? Identity(handle.fileDescriptor)) == identity ? url : nil
    }
}
