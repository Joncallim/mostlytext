import AppSettings
import EditorCore
import FileCore
import FileTree
import Foundation
import Themes
import Workspace

@MainActor
enum InstallationContentAdmission {
    struct RejectedInputTheme: Error {
        let name: String
        let fromDevelopment: Bool
    }

    nonisolated static func validateInputTheme(_ input: InstallationMigration.ThemeInput) throws {
        switch input {
        case let .catalog(names):
            try ThemeCatalogStore.validateInstallationCapacity(names)
        case let .file(name, bytes, fromDevelopment):
            do {
                _ = try ThemeFile.decode(bytes)
            } catch is ThemeFileError {
                throw RejectedInputTheme(name: name, fromDevelopment: fromDevelopment)
            }
        }
    }

    static func recovery(for locations: ApplicationStorageLocations) async throws -> SessionRecovery {
        let admission = WorkspaceSessionStore(fileURL: locations.session).inspectSession()
        guard admission.permitsPublication else { throw LegacyMigrationFailure.invalidRecord }
        let buffer = RecoveryBuffer(recoveryDirectory: locations.recovery)
        return try await SessionRecovery(session: admission.session ?? .empty, buffer: buffer)
    }

    static func validate(_ locations: ApplicationStorageLocations, preferences: InstallationPreferences,
                         themes: ThemeCatalogStore.InstallationContext = .migration) throws {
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
        try ThemeCatalogStore.validateInstallationThemes(in: locations.themes, context: themes)
    }
}
