import AppSettings
import FileCore
import Foundation
import Observation
import Themes
import Workspace

/// Required installation work precedes the independently skippable original-
/// MacDown offer. No normal owner may exist until this controller is ready.
@MainActor
@Observable
final class ApplicationMigrationStartup {
    enum Phase { case migrating, preservedReview, optionalImport, blocked, ready }
    private(set) var phase: Phase
    private(set) var optionalImport: LegacyImportStartup?
    private(set) var locations: ApplicationStorageLocations?
    private var launchRecovery: SessionRecovery?

    func takeLaunchRecovery() -> SessionRecovery? {
        guard phase == .ready else { return nil }
        defer { launchRecovery = nil }
        return launchRecovery
    }

    private(set) var reviewDirectory: URL?
    private(set) var rejectedTheme: RejectedInstallationTheme?
    private(set) var rejectedInputTheme: InstallationContentAdmission.RejectedInputTheme?
    private var publishedInstallation: PreparedInstallationMigration?
    private(set) var hasSeparateDevelopmentBackup = false
    var didBecomeReady: (() -> Void)?
    var canQuitWithoutSession: Bool {
        phase == .blocked || phase == .preservedReview ||
            (phase == .optionalImport && optionalImport?.canQuitWithoutSession == true)
    }

    private let publisher: InstallationPreferencesPublisher
    private let makeInstallation: @Sendable () async throws -> InstallationMigration
    private let source: @MainActor () throws -> InstallationPreferences
    private let relocate: @MainActor (ApplicationStorageLocations) async throws -> Void
    private let makeOptional: @MainActor (Bool) -> LegacyImportStartup
    private var installation: InstallationMigration?
    private var running = false

    init(disabled: Bool, publisher: InstallationPreferencesPublisher,
         makeInstallation: @escaping @Sendable () async throws -> InstallationMigration,
         source: @escaping @MainActor () throws -> InstallationPreferences,
         relocate: @escaping @MainActor (ApplicationStorageLocations) async throws -> Void,
         makeOptional: @escaping @MainActor (Bool) -> LegacyImportStartup) {
        phase = disabled ? .ready : .migrating
        self.publisher = publisher; self.makeInstallation = makeInstallation; self.source = source
        self.relocate = relocate; self.makeOptional = makeOptional
    }

    func begin() async {
        guard !running, phase == .migrating || phase == .blocked else { return }
        running = true; phase = .migrating
        reviewDirectory = nil
        rejectedTheme = nil
        rejectedInputTheme = nil
        defer { running = false }
        do {
            if let installation {
                // Retry may replan only before this transaction changed defaults.
                _ = try await installation.retireUnapplied(currentPreferences: publisher.snapshot())
                await installation.close()
                // Reopening can fail too. A later retry must never retire a closed journal.
                self.installation = nil
            }
            let installation = try await makeInstallation()
            self.installation = installation
            let prepared: PreparedInstallationMigration = if let resumed = try await installation
                .resumePublished() {
                resumed
            } else {
                try await installation.prepare(sourcePreferences: source(), currentPreferences: publisher.snapshot(),
                                               validateTheme: InstallationContentAdmission.validateInputTheme)
            }
            let published = try await publishIfNeeded(prepared, installation: installation)
            reviewDirectory = published.locations.preservedDirectory
            let pathsReady = try await installation.pathsAcknowledged(published)
            try validatePublished(published.locations, themes: published.isComplete && pathsReady
                ? .establishedCatalog : .migration)
            if !pathsReady {
                if published.adoptsDevelopment {
                    try await relocate(published.locations)
                }
                try validatePublished(published.locations, themes: .migration)
                try await installation.acknowledgePaths(published)
            }
            // Paths now belong to the final installation, including any
            // relocated documents. Resolve only drafts named by this session
            // before opening stores, accepting documents, or starting autosave.
            launchRecovery = try await InstallationContentAdmission.recovery(for: published.locations)
            locations = published.locations
            hasSeparateDevelopmentBackup = published.hasPreservedDevelopmentState && !published.adoptsDevelopment
            publishedInstallation = published
            if hasSeparateDevelopmentBackup, try await !installation.reviewAcknowledged(published) {
                phase = .preservedReview
            } else {
                await startOptional(published)
            }
        } catch let input as InstallationContentAdmission.RejectedInputTheme {
            rejectedInputTheme = input
            phase = .blocked
        } catch { phase = .blocked }
    }

    /// Never direct someone to change a staged or preserved copy.
    private func validatePublished(_ locations: ApplicationStorageLocations,
                                   themes: ThemeCatalogStore.InstallationContext) throws {
        do {
            try InstallationContentAdmission.validate(locations, preferences: publisher.snapshot(), themes: themes)
        } catch let failure as RejectedInstallationTheme {
            rejectedTheme = failure
            throw failure
        }
    }

    private func publishIfNeeded(_ prepared: PreparedInstallationMigration,
                                 installation: InstallationMigration) async throws -> PreparedInstallationMigration {
        var published = prepared
        if !prepared.isComplete {
            try InstallationContentAdmission.validate(prepared.locations, preferences: prepared.desiredPreferences)
            published = try await installation.publishFiles(prepared)
            if !published.preferencesAcknowledged {
                try await installation.revalidateSources(published)
                try Task.checkCancellation()
                try publisher.publish(desired: published.desiredPreferences,
                                      before: published.beforePreferenceDigests) {
                    guard try source().digests == published.sourcePreferenceDigests else {
                        throw UserDefaultsAppSettingsStore.LegacyPublicationFailure.sourceChanged
                    }
                }
                try await installation.acknowledgePreferences(published)
            }
            try await installation.complete(published)
        }
        return published
    }

    func continueWithCurrentInstallation() async {
        guard phase == .preservedReview, let installation, let publishedInstallation else { return }
        phase = .migrating
        do {
            try await installation.acknowledgeReview(publishedInstallation)
            await startOptional(publishedInstallation)
        } catch { phase = .blocked }
    }

    private func startOptional(_ published: PreparedInstallationMigration) async {
        let optional = makeOptional(published.completedOriginalImport)
        optionalImport = optional
        optional.didBecomeReady = { [weak self] in self?.finish() }
        phase = .optionalImport
        if optional.phase == .ready {
            finish()
        } else {
            await optional.begin()
        }
    }

    private func finish() {
        guard phase != .ready, locations != nil else { return }
        phase = .ready
        didBecomeReady?()
    }
}
