import AppKit
import AppSettings
import Darwin
import FileCore
import Foundation
@testable import MacDown2
import Synchronization
import Testing
import Workspace

@Suite("Required installation startup and managed references")
@MainActor
struct InstallationStartupTests {
    @MainActor final class Fixture {
        let root: URL
        let app = "app.mostlytext.tests.startup.\(UUID().uuidString)"
        let workspace = "app.mostlytext.tests.workspace.\(UUID().uuidString)"
        let publisher: InstallationPreferencesPublisher
        let store: UserDefaultsAppSettingsStore
        var old: URL {
            root.appendingPathComponent("Old", isDirectory: true)
        }

        var final: URL {
            root.appendingPathComponent("Final", isDirectory: true)
        }

        init() throws {
            var pattern = Array("/private/tmp/mtap-XXXXXX".utf8CString)
            root = try pattern.withUnsafeMutableBufferPointer {
                guard let start = $0.baseAddress,
                      let path = mkdtemp(start) else { throw LegacyMigrationFailure.unavailable(errno) }
                return URL(fileURLWithPath: String(cString: path), isDirectory: true)
            }
            publisher = try InstallationPreferencesPublisher(applicationDomain: app, workspaceDomain: workspace)
            store = try UserDefaultsAppSettingsStore(persistentDomainName: app)
            try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }

        func cleanup() {
            UserDefaults.standard.removePersistentDomain(forName: app)
            UserDefaults.standard.removePersistentDomain(forName: workspace)
            try? FileManager.default.removeItem(at: root)
        }

        func controller(beforeOpening: @escaping @Sendable () throws -> Void = {},
                        source: @escaping @MainActor () throws -> InstallationPreferences)
            -> ApplicationMigrationStartup {
            let old = old, final = final, root = root, app = app, workspace = workspace
            return ApplicationMigrationStartup(disabled: false,
                                               publisher: publisher,
                                               makeInstallation: {
                                                   try beforeOpening()
                                                   return try InstallationMigration(developmentDirectory: old,
                                                                                    developmentImportJournal: root
                                                                                        .appendingPathComponent(
                                                                                            "OldImport"
                                                                                        ),
                                                                                    currentDirectory: final
                                                                                        .appendingPathComponent(
                                                                                            "State"
                                                                                        ),
                                                                                    destinationDirectory: final,
                                                                                    applicationDomain: app,
                                                                                    workspaceDomain: workspace)
                                               },
                                               source: source,
                                               relocate: {
                                                   try await InstallationManagedPaths.relocate(from: old, to: $0)
                                               },
                                               makeOptional: { _ in
                                                   LegacyImportStartup(store: self.store, disabled: true,
                                                                       makeJournal: {
                                                                           throw LegacyMigrationFailure.invalidRecord
                                                                       },
                                                                       source: {
                                                                           throw LegacyMigrationFailure.invalidRecord
                                                                       },
                                                                       resolveFont: { _ in nil })
                                               })
        }
    }

    @Test func retryAfterTransientReopenFailureUsesAFreshJournal() async throws {
        let fixture = try Fixture(); defer { fixture.cleanup() }
        let openings = Mutex(0)
        var sourceUnavailable = true
        // A journal replay preserves development preferences exactly. The
        // updater must isolate those keys instead of deleting migration data.
        let source = try InstallationPreferences(application: [
            "development": true, "SUFeedURL": "https://legacy.invalid/old.xml",
            "SUEnableAutomaticChecks": true, "SUAutomaticallyUpdate": true,
        ], workspace: nil)
        let controller = fixture.controller(beforeOpening: {
            try openings.withLock { count in
                count += 1
                if count == 2 {
                    throw LegacyMigrationFailure.busy
                }
            }
        }, source: {
            if sourceUnavailable {
                sourceUnavailable = false
                throw LegacyMigrationFailure.busy
            }
            return source
        })
        var ready = 0
        controller.didBecomeReady = { ready += 1 }
        for _ in 0 ..< 2 {
            await controller.begin()
            #expect(controller.phase == .blocked && ready == 0)
            #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
        }
        await controller.begin()
        await controller.begin()
        #expect(controller.phase == .ready && ready == 1)
        #expect(openings.withLock { $0 } == 3)
        #expect(try fixture.publisher.snapshot().digests == source.digests)
        let imported = try #require(UserDefaults.standard.persistentDomain(forName: fixture.app))
        #expect(imported["SUEnableAutomaticChecks"] as? Bool == true)
        #expect(imported["SUFeedURL"] as? String == "https://legacy.invalid/old.xml")
        #expect(UserDefaults.standard.persistentDomain(forName: fixture.app + ".Updates") == nil)
    }
}

extension InstallationStartupTests {
    @Test func managedFolderBookmarkWithoutAnAliasRelocatesOnlyInsideOwnedState() async throws {
        let fixture = try Fixture(); defer { fixture.cleanup() }
        let folder = fixture.old.appendingPathComponent("Themes", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let bookmark = try folder.bookmarkData(options: .withSecurityScope)
        let session = WorkspaceSession(tabs: [TabRecord(id: UUID(), folderRootBookmark: bookmark)])
        #expect(WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
            .saveSessionVerified(session))
        let source = try InstallationPreferences(application: nil, workspace: nil)
        let controller = fixture.controller { source }
        await controller.begin()
        #expect(controller.phase == .ready)
        let locations = try #require(controller.locations)
        let migrated = try #require(WorkspaceSessionStore(fileURL: locations.session).loadSession())
        #expect(migrated.tabs.first?.folderRootAlias == locations.themes.standardizedFileURL)
        #expect(migrated.tabs.first?.folderRootBookmark != bookmark)
    }

    @Test func interveningSessionPublicationWinsOverCapturedMigrationSnapshot() throws {
        let fixture = try Fixture(); defer { fixture.cleanup() }
        let store = WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
        let first = WorkspaceSession(tabs: [TabRecord(id: UUID())])
        #expect(store.saveSessionVerified(first))
        let captured = try store.installationSnapshot()
        let later = WorkspaceSession(tabs: [TabRecord(id: UUID())])
        #expect(store.saveSessionVerified(later))
        #expect(!store.publishInstallationSession(first, expecting: captured.rawDigest))
        #expect(store.loadSession()?.tabs.first?.id == later.tabs.first?.id)
    }

    @Test func futureSessionBlocksOwnersAndQuitIsAvailableWithoutPublication() async throws {
        let fixture = try Fixture(); defer { fixture.cleanup() }
        let future = Data("{\"version\":999,\"tabs\":[]}".utf8)
        let file = fixture.old.appendingPathComponent("session.json")
        try future.write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        let source = try InstallationPreferences(application: ["legacy": true], workspace: nil)
        let controller = fixture.controller { source }
        var ready = 0; controller.didBecomeReady = { ready += 1 }
        await controller.begin()
        #expect(controller.phase == .blocked && controller.canQuitWithoutSession && ready == 0)
        #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
        #expect(try Data(contentsOf: file) == future)
    }

    @Test func populatedTargetRequiresPreservedBranchReviewBeforeReadiness() async throws {
        let fixture = try Fixture(); defer { fixture.cleanup() }
        UserDefaults.standard.setPersistentDomain(["current": true], forName: fixture.app)
        let source = try InstallationPreferences(application: ["development": true], workspace: nil)
        let controller = fixture.controller { source }
        var ready = 0; controller.didBecomeReady = { ready += 1 }
        let windowController = LegacyImportWindowController(startup: controller)
        let window = try #require(windowController.window)
        defer { window.close() }
        windowController.showWindow(nil)
        await controller.begin()
        #expect(controller.phase == .preservedReview && ready == 0)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        try await Task.sleep(for: .milliseconds(80))
        #expect(window.contentView?.bounds.size == NSSize(width: 590, height: 540))
        #expect(controller.hasSeparateDevelopmentBackup)
        let published = try #require(controller.locations)
        #expect(controller.reviewDirectory == published.preservedDirectory)
        #expect(controller.reviewDirectory?.deletingLastPathComponent().lastPathComponent == "installation-v1")
        await controller.continueWithCurrentInstallation()
        #expect(controller.phase == .ready && ready == 1)
        #expect(UserDefaults.standard.persistentDomain(forName: fixture.app)?["current"] as? Bool == true)
        #expect(UserDefaults.standard.persistentDomain(forName: fixture.app)?["development"] == nil)
    }
}

extension InstallationStartupTests {
    @Test func unreadableReferencedDraftBlocksLaunchUntilTheSamePayloadCanBeRead() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let recovery = RecoveryBuffer(recoveryDirectory: fixture.old.appendingPathComponent("Recovery"))
        let epoch = try await recovery.mintRecoveryEpoch()
        let id = UUID().uuidString
        let draft = "\u{feff}Résumé\r\n本文"
        try #require(await recovery.saveCurrentLifetime(content: draft, for: id, version: 1, epoch: epoch))
        let tab = TabRecord(id: UUID(), untitledDocumentID: id, documentRecoveryEpoch: epoch)
        let file = fixture.old.appendingPathComponent("session.json")
        try #require(WorkspaceSessionStore(fileURL: file).saveSessionVerified(WorkspaceSession(tabs: [tab])))
        let payload = await recovery.recoveryLocation(for: id, epoch: epoch)
        try Data([0xFF]).write(to: payload)
        let controller = fixture.controller { try InstallationPreferences(application: nil, workspace: nil) }
        var ready = 0
        controller.didBecomeReady = { ready += 1 }
        await controller.begin()
        #expect(controller.phase == .blocked && controller.canQuitWithoutSession && ready == 0)
        let current = fixture.final.appendingPathComponent("installation-v1/State")
        let session = current.appendingPathComponent("session.json")
        let record = try #require(WorkspaceSessionStore(fileURL: session).loadSession()?.tabs.first)
        #expect(record.id == tab.id && record.documentRecoveryEpoch == epoch)
        let published = current.appendingPathComponent("Recovery").appendingPathComponent(payload.lastPathComponent)
        #expect(try Data(contentsOf: published) == Data([0xFF]))
        try Data(draft.utf8).write(to: published)
        await controller.begin()
        #expect(controller.phase == .ready && ready == 1)
        #expect(try Data(contentsOf: payload) == Data([0xFF]))
        let receipt = try #require(controller.takeLaunchRecovery())
        #expect(controller.takeLaunchRecovery() == nil)
        // A second read could fail. Ordinary restore must use the admitted
        // bytes and original lifetime without consulting a different store.
        try Data([0xFF]).write(to: published)
        let tabs = TabStore(sessionStore: WorkspaceSessionStore(fileURL: session), recoveryBuffer: receipt.buffer)
        await tabs.restoreSessionIfNeeded(using: receipt)
        let document = try #require(tabs.tabs.first?.document)
        #expect(document.recoveryEpoch == epoch)
        #expect(document.text.utf8.elementsEqual(draft.utf8))
        #expect(document.state == .dirty)
    }
}
