@testable import AppSettings
import Darwin
import Foundation
import Testing

@Suite("Non-destructive whole installation migration")
@MainActor
struct InstallationMigrationTests {
    @Test func independentCopiesPreserveAuthoredBytesAndLaterEditsSurviveRestart() async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        try fixture.put("# e\u{301}\r\n日本語 👩🏽‍💻", relative: "Recovery/exact.recovery.md")
        try fixture.put("{\"id\":\"stable-theme\"}", relative: "Themes/custom.json")
        try fixture.put("{\"version\":1,\"snippets\":[]}", relative: "snippets.json")
        try fixture.put("#!/bin/sh\nprintf source", relative: "Commands/owned.sh")
        let source = try fixture.source(); let actor = try fixture.makeActor()
        let current = try fixture.publisher.snapshot()
        let prepared = try await actor.prepare(sourcePreferences: source, currentPreferences: current)
        #expect(!prepared.isComplete && prepared.adoptsDevelopment)
        #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
        let ready = try await fixture.finish(actor, prepared: prepared, source: source)
        let sourceURL = fixture.development.appendingPathComponent("Recovery/exact.recovery.md")
        let original = try Data(contentsOf: sourceURL)
        let working = try Data(contentsOf: ready.locations.recovery.appendingPathComponent("exact.recovery.md"))
        let backup = try Data(contentsOf: ready.locations.preservedDirectory
            .appendingPathComponent("Recovery/exact.recovery.md"))
        #expect(original == working && working == backup)
        var workingInfo = stat(); var backupInfo = stat()
        #expect(stat(ready.locations.recovery.appendingPathComponent("exact.recovery.md").path, &workingInfo) == 0)
        #expect(stat(
            ready.locations.preservedDirectory.appendingPathComponent("Recovery/exact.recovery.md").path,
            &backupInfo
        ) ==
            0)
        #expect(workingInfo.st_ino != backupInfo.st_ino)
        var recorded = stat()
        try #require(stat(sourceURL.path, &recorded) == 0)
        for copy in [workingInfo, backupInfo] {
            #expect(copy.st_mtimespec.tv_sec == recorded.st_mtimespec.tv_sec)
            #expect(copy.st_mtimespec.tv_nsec == recorded.st_mtimespec.tv_nsec)
        }
        #expect(!FileManager.default
            .isExecutableFile(atPath: ready.locations.commands.appendingPathComponent("owned.sh").path))
        try Data("later edit".utf8).write(to: ready.locations.recovery.appendingPathComponent("exact.recovery.md"))
        UserDefaults.standard.setPersistentDomain(["later": true], forName: fixture.appDomain)
        await actor.close()
        let reopened = try fixture.makeActor()
        let historical = try await reopened.resumePublished()
        #expect(historical?.isComplete == true)
        #expect(UserDefaults.standard.persistentDomain(forName: fixture.appDomain)?["later"] as? Bool == true)
        #expect(try Data(contentsOf: ready.locations.preservedDirectory
                .appendingPathComponent("Recovery/exact.recovery.md")) == original)
        await reopened.close()
    }

    @Test func populatedFinalProfileWinsAndDevelopmentBranchIsRecoverable() async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        try fixture.put("development unsaved", relative: "Recovery/unsaved.recovery.md")
        try FileManager.default.createDirectory(at: fixture.current, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let finalFile = fixture.current.appendingPathComponent("session.json")
        try Data("existing final".utf8).write(to: finalFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: finalFile.path)
        UserDefaults.standard.setPersistentDomain(["deliberate": false], forName: fixture.appDomain)
        let source = try fixture.source(); let actor = try fixture.makeActor()
        let prepared = try await actor.prepare(
            sourcePreferences: source,
            currentPreferences: fixture.publisher.snapshot()
        )
        #expect(!prepared.adoptsDevelopment)
        let ready = try await fixture.finish(actor, prepared: prepared, source: source)
        #expect(try String(contentsOf: ready.locations.session, encoding: .utf8) == "existing final")
        #expect(try String(
            contentsOf: ready.locations.preservedDirectory.appendingPathComponent("Recovery/unsaved.recovery.md"),
            encoding: .utf8
        ) == "development unsaved")
        #expect(UserDefaults.standard.persistentDomain(forName: fixture.appDomain)?["deliberate"] as? Bool == false)
        #expect(UserDefaults.standard.persistentDomain(forName: fixture.appDomain)?["appSettings.editor"] == nil)
        await actor.close()
    }

    @Test(arguments: [
        InstallationMigration.Checkpoint.afterPlan, .afterCopy, .afterPublish,
        .afterPreferenceAcknowledgement, .afterComplete,
    ])
    func eachInterruptedBoundaryResumesWithoutDeletingSources(point: InstallationMigration.Checkpoint) async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        try fixture.put("\u{feff}untitled\r\n", relative: "Recovery/epoch.recovery.md")
        let source = try fixture.source()
        let actor = try fixture.makeActor {
            if $0 == point {
                throw LegacyMigrationFailure.busy
            }
        }
        do {
            let prepared = try await actor.prepare(
                sourcePreferences: source,
                currentPreferences: fixture.publisher.snapshot()
            )
            _ = try await fixture.finish(actor, prepared: prepared, source: source)
            Issue.record("Expected the injected boundary to interrupt")
        } catch {}
        await actor.close()
        let resumed = try fixture.makeActor()
        let existing = try await resumed.resumePublished()
        let prepared: PreparedInstallationMigration = if let existing {
            existing
        } else {
            try await resumed.prepare(sourcePreferences: source, currentPreferences: fixture.publisher.snapshot())
        }
        if !prepared.isComplete {
            _ = try await fixture.finish(resumed, prepared: prepared, source: source)
        }
        #expect(try Data(contentsOf: fixture.development.appendingPathComponent("Recovery/epoch.recovery.md")) ==
            Data("\u{feff}untitled\r\n".utf8))
        #expect(try fixture.publisher.snapshot().digests == source.digests)
        await resumed.close()
    }

    @Test func sourceDriftAndDestinationDriftNeverOverwriteLaterValues() async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        try fixture.put("before", relative: "session.json")
        let source = try fixture.source(); let actor = try fixture.makeActor()
        let prepared = try await actor.prepare(
            sourcePreferences: source,
            currentPreferences: fixture.publisher.snapshot()
        )
        try fixture.put("after", relative: "session.json")
        await #expect(throws: LegacyMigrationFailure.changedStorage) { try await actor.publishFiles(prepared) }
        #expect(try fixture.publisher.snapshot().digests == ["absent", "absent"])
        await actor.close()
        UserDefaults.standard.setPersistentDomain(["later": true], forName: fixture.appDomain)
        #expect(throws: LegacyMigrationFailure.transactionExists) {
            try fixture.publisher.publish(desired: source, before: ["absent", "absent"], revalidateSource: {})
        }
        #expect(UserDefaults.standard.persistentDomain(forName: fixture.appDomain)?["later"] as? Bool == true)
    }

    @Test func partialDefaultsPublicationResumesButNeverRollsBackAThirdValue() throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        let source = try fixture.source()
        var interrupted = fixture.publisher
        interrupted.afterDomain = {
            if $0 == 0 {
                throw LegacyMigrationFailure.busy
            }
        }
        #expect(throws: LegacyMigrationFailure.busy) {
            try interrupted.publish(desired: source, before: ["absent", "absent"], revalidateSource: {})
        }
        try fixture.publisher.publish(desired: source, before: ["absent", "absent"], revalidateSource: {})
        #expect(try fixture.publisher.snapshot().digests == source.digests)
        UserDefaults.standard.setPersistentDomain(["later": "edited"], forName: fixture.workspaceDomain)
        #expect(throws: LegacyMigrationFailure.transactionExists) {
            try fixture.publisher.publish(desired: source, before: ["absent", "absent"], revalidateSource: {})
        }
    }

    @Test func unsafeSourceLinksAndOwnershipModesAreRefused() async throws {
        for symbolic in [true, false] {
            let fixture = try InstallationFixture(); defer { fixture.cleanup() }
            try fixture.put("owned", relative: "real")
            let alias = fixture.development.appendingPathComponent("alias")
            if symbolic {
                try FileManager.default.createSymbolicLink(
                    at: alias,
                    withDestinationURL: fixture.development.appendingPathComponent("real")
                )
            } else {
                try FileManager.default.linkItem(at: fixture.development.appendingPathComponent("real"), to: alias)
            }
            let actor = try fixture.makeActor(); let source = try fixture.source()
            await #expect(throws: LegacyMigrationFailure.unsafeStorage) {
                try await actor.prepare(sourcePreferences: source, currentPreferences: fixture.publisher.snapshot())
            }
            await actor.close()
        }
    }

    @Test func aSecondActorCannotConstructWritersUntilTheFirstOwnerCloses() async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        let actor = try fixture.makeActor()
        #expect(throws: LegacyMigrationFailure.busy) { try fixture.makeActor() }
        await actor.close()
        let second = try fixture.makeActor(); await second.close()
    }
}

extension InstallationMigrationTests {
    /// The first installer recorded original dates in its plan but only
    /// transferred file bytes. Recreate that exact interrupted boundary.
    @Test(arguments: ["single", "ordered", "reverseState", "reverseSource", "tied"])
    func earlierPublishedDraftsRequireTheSameChoice(scenario: String) async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        let prefix = String(repeating: "a", count: 64)
        let base = prefix + ".recovery.md"
        let recent = prefix + "." + UUID().uuidString + ".recovery.md"
        try fixture.put("old", relative: "Recovery/" + base)
        let original = fixture.development.appendingPathComponent("Recovery")
        try setDraftDate(original, base, 1_500_000_000)
        if scenario != "single" {
            try fixture.put("new", relative: "Recovery/" + recent)
            try setDraftDate(original, recent, 1_600_000_000)
        }
        let actor = try fixture.makeActor()
        let source = try fixture.source()
        let staged = try await actor.prepare(
            sourcePreferences: source,
            currentPreferences: fixture.publisher.snapshot()
        )
        let ready = try await actor.publishFiles(staged)
        await actor.close()
        let state = ready.locations.recovery
        let backup = ready.locations.preservedDirectory.appendingPathComponent("Recovery")
        for (folder, reverse) in [(state, "reverseState"), (backup, "reverseSource")] {
            try setDraftDate(folder, base, 1_700_000_000)
            if scenario != "single" {
                let delta: Double = scenario == "tied" ? 0 : (scenario == reverse ? -30 : 30)
                try setDraftDate(folder, recent, 1_700_000_000 + delta)
            }
        }
        let reopened = try fixture.makeActor()
        if scenario == "single" || scenario == "ordered" {
            let pending = try #require(try await reopened.resumePublished())
            let finished = try await fixture.finish(reopened, prepared: pending, source: source)
            #expect(finished.locations.recovery == state)
        } else {
            await #expect(throws: LegacyMigrationFailure.changedStorage) { try await reopened.resumePublished() }
        }
        await reopened.close()
        for folder in [original, state, backup] {
            #expect(try Data(contentsOf: folder.appendingPathComponent(base)) == Data("old".utf8))
        }
    }

    private func setDraftDate(_ folder: URL, _ name: String, _ seconds: Double) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: seconds)],
            ofItemAtPath: folder.appendingPathComponent(name).path
        )
    }

    @Test func freshlyStagedDatesAreVerifiedBeforePublishing() async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        let actor = try fixture.makeActor()
        try fixture.put("original", relative: "Recovery/a.recovery.md")
        let prepared = try await actor.prepare(sourcePreferences: fixture.source(),
                                               currentPreferences: fixture.publisher.snapshot())
        try setDraftDate(prepared.locations.recovery, "a.recovery.md", 1_500_000_000)
        await #expect(throws: LegacyMigrationFailure.changedStorage) { try await actor.publishFiles(prepared) }
        await actor.close()
    }
}

extension InstallationMigrationTests {
    @Test(arguments: ["legacy", "suffix", "nested"])
    func independentDraftNamesNeverCompeteOnResume(scenario: String) async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        let hash = String(repeating: "b", count: 64)
        let base = scenario == "legacy" ? "file___Users_writer_Todo.md" : hash
        let extra = switch scenario {
        case "legacy": "file___Users_writer_Todo.txt"
        case "nested": "Archive/" + hash + "." + UUID().uuidString
        default: hash + ".backup"
        }
        let first = base + ".recovery.md"
        let second = extra + ".recovery.md"
        let original = fixture.development.appendingPathComponent("Recovery")
        try fixture.put("first", relative: "Recovery/" + first)
        try fixture.put("second", relative: "Recovery/" + second)
        try setDraftDate(original, first, 1_500_000_000)
        try setDraftDate(original, second, 1_600_000_000)
        let actor = try fixture.makeActor()
        let staged = try await actor.prepare(sourcePreferences: fixture.source(),
                                             currentPreferences: fixture.publisher.snapshot())
        let ready = try await actor.publishFiles(staged)
        await actor.close()
        try setDraftDate(ready.locations.recovery, first, 1_700_000_000)
        let reopened = try fixture.makeActor()
        let resumed = try #require(try await reopened.resumePublished())
        #expect(!resumed.isComplete)
        #expect(try await reopened.retireUnapplied(currentPreferences: fixture.publisher.snapshot()))
        await reopened.close()
    }

    @Test(arguments: ["unchanged", "moved", "reverseState", "reverseSource", "acknowledged"])
    func interruptedPathHandoffChecksOnlyThePendingDraftChoice(scenario: String) async throws {
        let fixture = try InstallationFixture(); defer { fixture.cleanup() }
        let hash = String(repeating: "a", count: 64)
        let direct = hash + ".recovery.md"
        let newer = hash + "." + UUID().uuidString + ".recovery.md"
        let original = fixture.development.appendingPathComponent("Recovery")
        try fixture.put("direct", relative: "Recovery/" + direct)
        try fixture.put("uuid", relative: "Recovery/" + newer)
        try setDraftDate(original, direct, 1_500_000_000)
        try setDraftDate(original, newer, 1_600_000_000)
        let actor = try fixture.makeActor()
        let source = try fixture.source()
        let prepared = try await actor.prepare(
            sourcePreferences: source,
            currentPreferences: fixture.publisher.snapshot()
        )
        let ready = try await fixture.finish(actor, prepared: prepared, source: source)
        if scenario == "acknowledged" {
            try await actor.acknowledgePaths(ready)
        }
        await actor.close()
        let saved = ready.locations.preservedDirectory.appendingPathComponent("Recovery")
        let state = ready.locations.recovery
        if scenario == "moved" {
            try FileManager.default.moveItem(at: state.appendingPathComponent(newer),
                                             to: state.appendingPathComponent("destination.recovery.md"))
        } else if scenario != "unchanged" {
            try setDraftDate(scenario == "reverseSource" ? saved : state, direct, 1_700_000_000)
        }
        let reopened = try fixture.makeActor()
        let resumed = try #require(try await reopened.resumePublished())
        try #require(resumed.isComplete)
        if scenario.hasPrefix("reverse") {
            await #expect(throws: LegacyMigrationFailure.changedStorage) {
                try await reopened.pathsAcknowledged(resumed)
            }
        } else {
            let acknowledged = try await reopened.pathsAcknowledged(resumed)
            #expect(acknowledged == (scenario == "acknowledged"))
        }
        await reopened.close()
        #expect(try Data(contentsOf: saved.appendingPathComponent(newer)) == Data("uuid".utf8))
    }
}

extension InstallationMigrationTests {
    /// A case-sensitive installation can contain both physical directories.
    /// Exercise the plan even on a case-insensitive test volume.
    @Test func matchingDigestInAnotherFolderIsNotACompetingRevision() throws {
        let digest = String(repeating: "d", count: 64)
        let epoch = UUID().uuidString.lowercased()
        func record(_ name: String) -> InstallationTreeEntry {
            InstallationTreeEntry(path: name + ".recovery.md", directory: false,
                                  identity: InstallationFileIdentity(stat()), digest: nil)
        }

        let main = try #require(record("Recovery/" + digest).recoveryFamily)
        let alias = try #require(record("recovery/" + digest).recoveryFamily)
        #expect(main != alias)
        #expect(record("Recovery/" + digest + "." + epoch).recoveryFamily == main)
        #expect(record("recovery/" + digest + "." + epoch).recoveryFamily == alias)
        #expect(record("Recovery/" + digest + ".backup").recoveryFamily == nil)
        #expect(record("Recovery/Archive/" + digest).recoveryFamily == nil)
        #expect(record("Recovery/" + digest.uppercased()).recoveryFamily == nil)
    }
}
