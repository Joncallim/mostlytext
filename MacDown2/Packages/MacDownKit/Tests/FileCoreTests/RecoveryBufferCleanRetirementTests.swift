@testable import FileCore
import Foundation
import Testing

struct RecoveryBufferCleanRetirementTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let id = "file:///fixtures/Gone.md"

    @Test(arguments: ["live", "restarted", "marker removed"])
    func closingBeforeTheFirstDraftRejectsDelayedWrites(_ order: String) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let closed = try await buffer.mintRecoveryEpoch()
        let old = await buffer.recoveryLocation(for: id, epoch: closed)
        try #require(await buffer.retireWithOutcome(for: id, epoch: closed).isAbsent)
        if order == "marker removed" {
            let marker = old.deletingPathExtension().deletingPathExtension().appendingPathExtension("retired")
            try FileManager.default.removeItem(at: marker)
        }

        let writer = order == "live" ? buffer : RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await !writer.saveCurrentLifetime(content: "old", for: id, version: 1, epoch: closed))
        try await writer.save(content: "late", for: id, version: .max, epoch: closed)
        #expect(try await writer.load(for: id, epoch: closed) == nil)
        #expect(try await writer.load(for: id) == nil)

        let renewed = try await writer.mintRecoveryEpoch()
        try #require(try await writer.saveCurrentLifetime(content: "new", for: id, version: 2, epoch: renewed))
        #expect(try await writer.load(for: id, epoch: renewed) == "new")
        try #require(await writer.retireWithOutcome(for: id, epoch: renewed).isAbsent)
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test(arguments: [false, true])
    func rejectionStartsAtDurableRetirement(evenIfMarkerFails: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let hooks = RecoveryBufferHooks(beforeMarkerWrite: { url in
            if (url.pathExtension == "retired") == evenIfMarkerFails {
                throw CocoaError(.fileWriteNoPermission)
            }
        })
        let buffer = RecoveryBuffer(recoveryDirectory: directory, hooks: hooks)
        let closed = try await buffer.mintRecoveryEpoch()
        #expect(await !buffer.retireWithOutcome(for: id, epoch: closed).isAbsent)
        if evenIfMarkerFails {
            #expect(try await !buffer.saveCurrentLifetime(content: "late", for: id, version: 2, epoch: closed))
        }
        let retry = RecoveryBuffer(recoveryDirectory: directory)
        let saved = try await retry.saveCurrentLifetime(content: "retry", for: id, version: 3, epoch: closed)
        #expect(saved == !evenIfMarkerFails)
        #expect(await retry.retireWithOutcome(for: id, epoch: closed).isAbsent)
    }

    @Test func retiringAnUnusedEpochDoesNotEvictTheCurrentOwnerOrAnotherLiveDocument() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let other = try await buffer.mintRecoveryEpoch()
        let current = try await buffer.mintRecoveryEpoch()
        try #require(try await buffer.saveCurrentLifetime(content: "a", for: id, version: 1, epoch: current))
        let unused = try await buffer.mintRecoveryEpoch()
        try #require(await buffer.retireWithOutcome(for: id, epoch: unused).isAbsent)
        #expect(try await !buffer.saveCurrentLifetime(content: "late", for: id, version: 5, epoch: unused))
        #expect(try await buffer.saveCurrentLifetime(content: "b", for: id, version: 2, epoch: current))
        #expect(try await buffer.saveCurrentLifetime(content: "c", for: "other", version: 1, epoch: other))
        let reader = RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await reader.load(for: id, epoch: current) == "b")
        #expect(try await reader.load(for: "other", epoch: other) == "c")
    }

    @Test(arguments: [false, true])
    func aStillLiveFirstEditOutlivesAnotherUnusedEpochOfTheSameFile(restored: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let live = try await buffer.mintRecoveryEpoch()
        let closed = try await buffer.mintRecoveryEpoch()
        try #require(await buffer.retireWithOutcome(for: id, epoch: closed).isAbsent)
        let writer = restored ? RecoveryBuffer(recoveryDirectory: directory) : buffer
        if restored {
            await writer.adoptRecoveryEpoch(live)
        }
        #expect(try await writer.saveCurrentLifetime(content: "first edit", for: id, version: 1, epoch: live))
        #expect(try await !writer.saveCurrentLifetime(content: "late", for: id, version: 1, epoch: closed))
        #expect(try await writer.load(for: id, epoch: live) == "first edit")
    }

    @Test func reservedTabRejectsAnotherKeyAndSurvivesRefusedLedgerWrite() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = RecoveryBuffer(recoveryDirectory: directory)
        let original = try await FileDocument.create(recoveryBuffer: writer, documentID: "cafe\u{301}")
        try #require(await writer.retireWithOutcome(for: original.id, epoch: original.recoveryEpoch).isAbsent)
        let epoch = try await writer.reserveCloseSuccessor(of: original)
        #expect(try await !writer.saveCurrentLifetime(content: "wrong", for: "café", version: 1, epoch: epoch))
        _ = await writer.acknowledgeMigration(
            from: "café", sourceEpoch: original.recoveryEpoch, to: "café", destinationEpoch: epoch
        )
        try await writer.save(content: "late", for: original.id, version: 2, epoch: epoch)
        #expect(try await writer.load(for: original.id) == nil)
        let ledger = directory.appendingPathComponent("recovery-fences.json")
        let before = try Data(contentsOf: ledger)
        try FileManager.default.removeItem(at: ledger)
        try FileManager.default.createDirectory(at: ledger, withIntermediateDirectories: false)
        let fresh = original.withReplacementRecoveryLifetime(epoch).edited(text: "edited after refusal\r\n")
        #expect(await !fresh.persistRecovery())
        #expect(try await writer.load(for: original.id) == nil)
        #expect(try await writer.pendingMigrations().isEmpty)
        try FileManager.default.removeItem(at: ledger)
        try before.write(to: ledger)
        #expect(await fresh.persistRecovery())
        #expect(await fresh.persistRecovery())
        let reader = RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await reader.load(for: original.id, epoch: original.recoveryEpoch) == fresh.text)
        #expect(try await reader.pendingMigrations().count == 1)
    }

    @Test func aReservedTabCannotReplaceACompetingOwner() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = RecoveryBuffer(recoveryDirectory: directory)
        let original = try await FileDocument.create(recoveryBuffer: writer, documentID: id)
        try #require(await writer.retireWithOutcome(for: id, epoch: original.recoveryEpoch).isAbsent)
        let epoch = try await writer.reserveCloseSuccessor(of: original)
        let other = try await writer.mintRecoveryEpoch()
        try #require(try await writer.saveCurrentLifetime(content: "live", for: id, version: 1, epoch: other))
        #expect(try await !writer.saveCurrentLifetime(content: "wrong", for: id, version: 2, epoch: epoch))
        #expect(try await writer.load(for: id, epoch: other) == "live")
        #expect(try await writer.pendingMigrations().isEmpty)
    }
}
