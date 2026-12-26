import AppSettings
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension InstallationStartupTests {
    @Test(arguments: ["original", "dotted", "fileDocument"])
    func managedSnippetDraftRelocatesWithExactEpochAndOrdinaryRestore(variant: String) async throws {
        let fixture = try Fixture(); defer { fixture.cleanup() }
        let draft = try await seedManagedDraft(fixture, useDocumentID: variant == "fileDocument")
        if variant != "original" {
            // Retain the original fixture's raw key and separately test
            // the standardized key that FileDocument creates today.
            let alias = try #require(URL(string: fixture.old.absoluteString + "./snippets.json"))
            try #require(alias.absoluteString != draft.snippet.absoluteString)
            try #require(alias.standardizedFileURL == draft.snippet.standardizedFileURL)
            let store = WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
            var session = try #require(store.loadSession())
            session.tabs[0].fileURL = alias
            try #require(store.saveSessionVerified(session))
            try #require(store.loadSession()?.tabs.first?.fileURL?.absoluteString == alias.absoluteString)
        }
        let originalBytes = try Data(contentsOf: fixture.old.appendingPathComponent("session.json"))
        return try await verifyManagedDraft(
            fixture,
            snippet: draft.snippet,
            draft: draft.text,
            epoch: draft.epoch,
            originalBytes: originalBytes
        )
    }

    @Test func relocationRefusesTwoDifferentDraftsForTheSameLifetime() async throws {
        let fixture = try Fixture(); defer { fixture.cleanup() }
        let draft = try await seedManagedDraft(fixture)
        try FileManager.default.copyItem(at: fixture.old, to: fixture.final)
        let locations = ApplicationStorageLocations(dataDirectory: fixture.final, preservedDirectory: fixture.old)
        let previousSession = try Data(contentsOf: locations.session)
        let buffer = RecoveryBuffer(recoveryDirectory: locations.recovery)
        await buffer.adoptRecoveryEpoch(draft.epoch)
        let destination = locations.snippets.standardizedFileURL.absoluteString
        let different = draft.text + "Later\r\n"
        try #require(try await buffer.saveCurrentLifetime(
            content: different, for: destination, version: 2, epoch: draft.epoch
        ))
        await #expect(throws: LegacyMigrationFailure.invalidRecord) {
            try await InstallationManagedPaths.relocate(from: fixture.old, to: locations)
        }
        let reopened = RecoveryBuffer(recoveryDirectory: locations.recovery)
        #expect(try Data(contentsOf: locations.session) == previousSession)
        #expect(try await reopened.load(for: draft.snippet.absoluteString, epoch: draft.epoch)?
            .utf8.elementsEqual(draft.text.utf8) == true)
        #expect(try await reopened.load(for: destination, epoch: draft.epoch)?
            .utf8.elementsEqual(different.utf8) == true)
    }

    private struct ManagedDraft {
        let snippet: URL
        let text: String
        let epoch: UUID
    }

    private func seedManagedDraft(_ fixture: Fixture, useDocumentID: Bool = false) async throws -> ManagedDraft {
        let snippet = fixture.old.appendingPathComponent("snippets.json")
        try Data("{\"version\":1,\"snippets\":[]}".utf8).write(to: snippet)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: snippet.path)
        let recovery = RecoveryBuffer(recoveryDirectory: fixture.old.appendingPathComponent("Recovery"))
        let epoch = try await recovery.mintRecoveryEpoch()
        let draft = "{\"version\":1,\"snippets\":[]}\r\n\u{feff}日本語"
        let current = FileDocument(fileURL: snippet, recoveryBuffer: recovery)
        try #require(try await recovery.saveCurrentLifetime(
            content: draft,
            for: useDocumentID ? current.id : snippet.absoluteString,
            version: 1,
            epoch: epoch
        ))
        let session = WorkspaceSession(tabs: [
            TabRecord(id: UUID(), fileURL: snippet,
                      documentRecoveryEpoch: epoch, cursorPosition: 3,
                      selectionLength: 2),
        ])
        let oldStore = WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
        #expect(oldStore.saveSessionVerified(session))
        return ManagedDraft(snippet: snippet, text: draft, epoch: epoch)
    }

    private func verifyManagedDraft(_ fixture: Fixture, snippet _: URL, draft: String,
                                    epoch: UUID, originalBytes: Data) async throws {
        let source = try InstallationPreferences(
            application: ["appSettings.editor": JSONEncoder().encode(EditorSettings(smartHome: false))],
            workspace: ["sidebarVisible": false]
        )
        let controller = fixture.controller { source }
        var ready = 0
        controller.didBecomeReady = { ready += 1 }
        #expect(ready == 0)
        await controller.begin()
        #expect(controller.phase == .ready && ready == 1)
        let locations = try #require(controller.locations)
        let migrated = try #require(WorkspaceSessionStore(fileURL: locations.session).loadSession())
        #expect(migrated.tabs.first?.fileURL == locations.snippets.standardizedFileURL)
        #expect(migrated.tabs.first?.documentRecoveryEpoch == epoch)
        #expect(migrated.tabs.first?.cursorPosition == 3 && migrated.tabs.first?.selectionLength == 2)
        let currentRecovery = RecoveryBuffer(recoveryDirectory: locations.recovery)
        let text = try await currentRecovery.load(
            for: locations.snippets.standardizedFileURL.absoluteString,
            epoch: epoch
        )
        #expect(text?.utf8.elementsEqual(draft.utf8) == true)
        #expect(try Data(contentsOf: fixture.old.appendingPathComponent("session.json")) == originalBytes)
        #expect(try Data(contentsOf: locations.preservedDirectory.appendingPathComponent("session.json")) ==
            originalBytes)
        // No local app/GUI owner exists. The ordinary session model alone can restore this identity.
        let tabs = TabStore(
            sessionStore: WorkspaceSessionStore(fileURL: locations.session),
            recoveryBuffer: currentRecovery
        )
        await tabs.restoreSessionIfNeeded()
        #expect(tabs.tabs.first?.document.text.utf8.elementsEqual(draft.utf8) == true,
                "restored count: \(tabs.tabs.count), text: \(String(reflecting: tabs.tabs.first?.document.text))")
    }
}

extension InstallationStartupTests {
    @Test(arguments: [false, true])
    func previouslyMovedDraftMustBelongToThePublishedDestination(diverted: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let draft = try await seedManagedDraft(fixture)
        try FileManager.default.copyItem(at: fixture.old, to: fixture.final)
        let locations = ApplicationStorageLocations(dataDirectory: fixture.final, preservedDirectory: fixture.old)
        let session = try Data(contentsOf: locations.session)
        let buffer = RecoveryBuffer(recoveryDirectory: locations.recovery)
        await buffer.adoptRecoveryEpoch(draft.epoch)
        let intended = locations.snippets.standardizedFileURL
        let target = diverted ? fixture.final.appendingPathComponent("third.json") : intended
        let moved = await buffer.migrateWithOutcome(
            from: draft.snippet.absoluteString, to: target.absoluteString, content: draft.text,
            sourceEpoch: draft.epoch, destinationEpoch: draft.epoch
        )
        try #require(moved.isComplete)
        let links = try await buffer.pendingMigrations()
        try #require(links.count == 1)
        if diverted {
            await #expect(throws: LegacyMigrationFailure.invalidRecord) {
                try await InstallationManagedPaths.relocate(from: fixture.old, to: locations)
            }
            #expect(try Data(contentsOf: locations.session) == session)
        } else {
            // Simulate an interruption after the durable move, before the
            // old session's path was changed. Reopen with fresh readers.
            try await InstallationManagedPaths.relocate(from: fixture.old, to: locations)
        }
        let reopened = RecoveryBuffer(recoveryDirectory: locations.recovery)
        #expect(try await reopened.pendingMigrations() == links)
        #expect(try await reopened.load(for: target.absoluteString, epoch: draft.epoch)?
            .utf8.elementsEqual(draft.text.utf8) == true)
        if diverted {
            #expect(try await reopened.load(for: intended.absoluteString, epoch: draft.epoch) == nil)
        } else {
            let store = WorkspaceSessionStore(fileURL: locations.session)
            let record = try #require(store.loadSession()?.tabs.first)
            #expect(record.fileURL == intended && record.documentRecoveryEpoch == draft.epoch)
            let tabs = TabStore(sessionStore: store, recoveryBuffer: reopened)
            await tabs.restoreSessionIfNeeded()
            #expect(tabs.tabs.first?.document.text.utf8.elementsEqual(draft.text.utf8) == true)
        }
    }

    @Test(arguments: [false, true])
    func relocationRejectsAnOrdinaryTabAlreadyAtTheMappedDestination(variant: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let draft = try await seedManagedDraft(fixture)
        try FileManager.default.copyItem(at: fixture.old, to: fixture.final)
        let locations = ApplicationStorageLocations(dataDirectory: fixture.final, preservedDirectory: fixture.old)
        let store = WorkspaceSessionStore(fileURL: locations.session)
        var session = try #require(store.loadSession())
        let name = variant ? "SNIPPETS.json" : "snippets.json"
        let alias = fixture.final.appendingPathComponent(name)
        if variant, !PhysicalFileIdentity.matches(alias, locations.snippets) {
            // This volume distinguishes names by case.
            return
        }
        session.tabs.append(TabRecord(id: UUID(), fileURL: alias))
        try #require(store.saveSessionVerified(session))
        let bytes = try Data(contentsOf: locations.session)
        await #expect(throws: LegacyMigrationFailure.invalidRecord) {
            try await InstallationManagedPaths.relocate(from: fixture.old, to: locations)
        }
        let fresh = RecoveryBuffer(recoveryDirectory: locations.recovery)
        #expect(try Data(contentsOf: locations.session) == bytes)
        #expect(try await fresh.pendingMigrations().isEmpty)
        #expect(try await fresh.load(for: draft.snippet.absoluteString, epoch: draft.epoch)?
            .utf8.elementsEqual(draft.text.utf8) == true)
        #expect(try await fresh.load(for: locations.snippets.standardizedFileURL.absoluteString,
                                     epoch: draft.epoch) == nil)
    }
}

extension InstallationStartupTests {
    @Test(arguments: [false, true])
    func destinationOnlyRecoveryNeedsALegacySessionOrTheMatchingRedirect(legacy: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let old = fixture.old.appendingPathComponent("snippets.json")
        try Data("{}".utf8).write(to: old)
        let epoch = legacy ? nil : UUID()
        let tab = TabRecord(id: UUID(), fileURL: old, documentRecoveryEpoch: epoch)
        let store = WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
        try #require(store.saveSessionVerified(WorkspaceSession(tabs: [tab])))
        try FileManager.default.copyItem(at: fixture.old, to: fixture.final)
        let locations = ApplicationStorageLocations(dataDirectory: fixture.final, preservedDirectory: fixture.old)
        let snapshot = try Data(contentsOf: locations.session)
        let buffer = RecoveryBuffer(recoveryDirectory: locations.recovery)
        let destination = locations.snippets.standardizedFileURL.absoluteString
        let text = "draft e\u{301}\r\n"
        if let epoch {
            await buffer.adoptRecoveryEpoch(epoch)
            try #require(try await buffer.saveCurrentLifetime(
                content: text,
                for: destination,
                version: 1,
                epoch: epoch
            ))
            await #expect(throws: LegacyMigrationFailure.invalidRecord) {
                try await InstallationManagedPaths.relocate(from: fixture.old, to: locations)
            }
            #expect(try Data(contentsOf: locations.session) == snapshot)
        } else {
            let saved = RecoveryBuffer(recoveryDirectory: fixture.old.appendingPathComponent("Recovery"))
            try await saved.save(content: text, for: old.absoluteString)
            try await buffer.save(content: text, for: old.absoluteString)
            let moved = await buffer.migrateWithOutcome(from: old.absoluteString, to: destination, content: text)
            try #require(moved.isComplete)
            try await InstallationManagedPaths.relocate(from: fixture.old, to: locations)
            let final = WorkspaceSessionStore(fileURL: locations.session)
            #expect(final.loadSession()?.tabs.first?.fileURL == locations.snippets.standardizedFileURL)
        }
        let fresh = RecoveryBuffer(recoveryDirectory: locations.recovery)
        #expect(try await fresh.pendingMigrations().isEmpty)
        #expect(try await fresh.load(for: destination, epoch: epoch)?.utf8.elementsEqual(text.utf8) == true)
    }
}

extension InstallationStartupTests {
    @Test(arguments: ["source", "destination", "unrelated", "noBackup"])
    func anUnversionedSessionCannotPromoteSomeOtherLifetime(_ owner: String) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let old = fixture.old.appendingPathComponent("snippets.json")
        try Data("{}".utf8).write(to: old)
        let tab = TabRecord(id: UUID(), fileURL: old)
        let store = WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
        try #require(store.saveSessionVerified(WorkspaceSession(tabs: [tab])))
        try FileManager.default.copyItem(at: fixture.old, to: fixture.final)
        let locations = ApplicationStorageLocations(dataDirectory: fixture.final, preservedDirectory: fixture.old)
        let original = try Data(contentsOf: locations.session)
        let buffer = RecoveryBuffer(recoveryDirectory: locations.recovery)
        let destination = locations.snippets.standardizedFileURL.absoluteString
        let source = old.standardizedFileURL.absoluteString
        let shadowed = owner == "source" ? source : destination
        let epoch = try await buffer.mintRecoveryEpoch()
        if owner != "unrelated" {
            try await buffer.save(content: "Before e\u{301}\r\n", for: shadowed)
        }
        if owner == "destination" {
            try await buffer.save(content: "After é\r\n", for: source)
        }
        if owner != "noBackup" {
            let prior = owner == "unrelated" ? [:] : try recoveryBytes(locations.recovery)
            for name in prior.keys {
                try FileManager.default.setAttributes(
                    [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)],
                    ofItemAtPath: locations.recovery.appendingPathComponent(name).path
                )
            }
            try #require(try await buffer.saveCurrentLifetime(
                content: "After é\r\n", for: shadowed, version: 1, epoch: epoch
            ))
            try #require(try await buffer.load(for: shadowed) == "After é\r\n")
        }
        let before = try recoveryBytes(locations.recovery)
        await #expect(throws: LegacyMigrationFailure.invalidRecord) {
            try await InstallationManagedPaths.relocate(from: fixture.old, to: locations)
        }
        #expect(try Data(contentsOf: locations.session) == original)
        #expect(try recoveryBytes(locations.recovery) == before)
    }

    private func recoveryBytes(_ root: URL) throws -> [String: Data] {
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        return try Dictionary(uniqueKeysWithValues: files.filter { $0.pathExtension == "md" }.map {
            try ($0.lastPathComponent, Data(contentsOf: $0))
        })
    }
}

extension InstallationStartupTests {
    @Test(arguments: [false, true])
    func legacyOwnerSurvivesALaterCopyOrAnInterruptedDirectMove(interrupted: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let url = fixture.old.appendingPathComponent("snippets.json")
        try Data("{}".utf8).write(to: url)
        let source = url.standardizedFileURL.absoluteString
        let old = fixture.old.appendingPathComponent("Recovery")
        let saved = RecoveryBuffer(recoveryDirectory: old)
        let epoch = try await saved.mintRecoveryEpoch()
        let first = "\u{feff}Selected e\u{301}\r\n"
        try #require(try await saved.saveCurrentLifetime(content: first, for: source, version: 1, epoch: epoch))
        let payload = await saved.recoveryLocation(for: source, epoch: epoch)
        let selected = interrupted ? "Newer legacy draft\r\n" : first
        if interrupted {
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)], ofItemAtPath: payload.path
            )
            try await saved.save(content: selected, for: source)
        }
        try #require(try await saved.load(for: source)?.utf8.elementsEqual(selected.utf8) == true)
        let tab = TabRecord(id: UUID(), fileURL: url)
        let store = WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
        try #require(store.saveSessionVerified(WorkspaceSession(tabs: [tab])))
        let untouched = try recoveryBytes(old)
        try FileManager.default.copyItem(at: fixture.old, to: fixture.final)
        let locations = ApplicationStorageLocations(dataDirectory: fixture.final, preservedDirectory: fixture.old)
        let destination = locations.snippets.standardizedFileURL.absoluteString
        if interrupted {
            let buffer = RecoveryBuffer(recoveryDirectory: locations.recovery)
            let moved = await buffer.migrateWithOutcome(from: source, to: destination, content: selected)
            try #require(moved.isComplete)
            try #require(try await buffer.load(for: source)?.utf8.elementsEqual(first.utf8) == true)
        }
        try await InstallationManagedPaths.relocate(from: fixture.old, to: locations)
        let fresh = RecoveryBuffer(recoveryDirectory: locations.recovery)
        #expect(try await fresh.load(for: destination)?.utf8.elementsEqual(selected.utf8) == true)
        #expect(try await fresh.load(for: source, epoch: epoch)?.utf8.elementsEqual(first.utf8) == true)
        #expect(try recoveryBytes(old) == untouched)
        let sessions = WorkspaceSessionStore(fileURL: locations.session)
        #expect(sessions.loadSession()?.tabs.first?.fileURL == locations.snippets.standardizedFileURL)
        let tabs = TabStore(sessionStore: sessions, recoveryBuffer: fresh)
        await tabs.restoreSessionIfNeeded()
        #expect(tabs.tabs.first?.document.text.utf8.elementsEqual(selected.utf8) == true)
    }
}

extension InstallationStartupTests {
    @Test(arguments: ["Recovery", "recovery"])
    func productionStagingKeepsTheNewestEligibleDraftFromTheOriginalInstallation(directory: String) async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        let url = fixture.old.appendingPathComponent("snippets.json")
        try Data(#"{"version":1,"snippets":[]}"#.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        let key = url.standardizedFileURL.absoluteString
        let old = fixture.old.appendingPathComponent(directory)
        if directory != "Recovery", try fixture.old.resourceValues(
            forKeys: [.volumeSupportsCaseSensitiveNamesKey]
        ).volumeSupportsCaseSensitiveNames == true {
            return
        }
        let buffer = RecoveryBuffer(recoveryDirectory: old)
        let past = "older\r\n"
        let latest = "\u{feff}newer e\u{301}\r\n"
        try await buffer.save(content: past, for: key)
        try #require(PhysicalFileIdentity.matches(old, fixture.old.appendingPathComponent("Recovery")))
        let name = try #require(try recoveryBytes(old).keys.first)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_600_000_000)],
            ofItemAtPath: old.appendingPathComponent(name).path
        )
        let epoch = try await buffer.mintRecoveryEpoch()
        try #require(try await buffer.saveCurrentLifetime(content: latest, for: key, version: 1, epoch: epoch))
        try #require(try await buffer.load(for: key)?.utf8.elementsEqual(latest.utf8) == true)
        let session = WorkspaceSession(tabs: [TabRecord(id: UUID(), fileURL: url)])
        try #require(WorkspaceSessionStore(fileURL: fixture.old.appendingPathComponent("session.json"))
            .saveSessionVerified(session))
        let control = try recoveryBytes(old)
        let controller = fixture.controller { try InstallationPreferences(application: nil, workspace: nil) }
        await controller.begin()
        try #require(controller.phase == .ready)
        let locations = try #require(controller.locations)
        let saved = locations.preservedDirectory.appendingPathComponent("Recovery")
        #expect(try recoveryBytes(old) == control)
        #expect(try recoveryBytes(saved) == control)
        let tabs = TabStore(sessionStore: WorkspaceSessionStore(fileURL: locations.session),
                            recoveryBuffer: RecoveryBuffer(recoveryDirectory: locations.recovery))
        await tabs.restoreSessionIfNeeded()
        #expect(tabs.tabs.first?.document.text.utf8.elementsEqual(latest.utf8) == true)
        #expect(try Data(contentsOf: locations.recovery.appendingPathComponent(name)) == Data(past.utf8))
    }
}
