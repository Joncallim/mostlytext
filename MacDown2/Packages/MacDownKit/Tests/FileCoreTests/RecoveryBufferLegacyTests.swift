@testable import FileCore
import Foundation
import Testing

@Test func legacyDeletionLedgerSurvivesAFailedPromotionAndRetries() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let legacy = directory.appendingPathComponent("plain.recovery.md")
    try "legacy draft".write(to: legacy, atomically: true, encoding: .utf8)
    let failure = LegacyRemovalFailure()
    let recovery = RecoveryBuffer(
        recoveryDirectory: directory,
        beforeSourceRemoval: { _ in try failure.failOnce() }
    )
    let epoch = UUID()

    #expect(try await recovery.load(for: "plain") == "legacy draft")
    await #expect(throws: Error.self) {
        try await recovery.save(content: "new draft", for: "plain", version: 1, epoch: epoch)
    }
    #expect(FileManager.default.fileExists(atPath: legacy.path))

    try await recovery.save(content: "new draft", for: "plain", version: 2, epoch: epoch)
    #expect(!FileManager.default.fileExists(atPath: legacy.path))
    #expect(try await recovery.load(for: "plain", epoch: epoch) == "new draft")
}

@Test func durableFenceRejectsAnOldLifetimeAfterRestartAndMarkerCompaction() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let oldEpoch = UUID()
    let first = RecoveryBuffer(recoveryDirectory: directory)
    try await first.save(content: "old", for: "document", version: 1, epoch: oldEpoch)
    #expect(await (first.retireWithOutcome(for: "document", epoch: oldEpoch)).isAbsent)

    for index in 0 ..< 300 {
        let id = "document-\(index)"
        let epoch = UUID()
        try await first.save(content: id, for: id, version: 1, epoch: epoch)
        #expect(await (first.retireWithOutcome(for: id, epoch: epoch)).isAbsent)
    }

    let markerCount = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "retired" }
        .count
    #expect(markerCount <= 256)

    let restarted = RecoveryBuffer(recoveryDirectory: directory)
    #expect(try await !(restarted.saveCurrentLifetime(
        content: "late",
        for: "document",
        version: 2,
        epoch: oldEpoch
    )))
    #expect(try await restarted.load(for: "document", epoch: oldEpoch) == nil)
}

@Test func highBitManagedEpochRetiresWithoutSignedFenceArithmetic() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let highBitEpoch = UUID(uuid: (
        0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x80, 0x00,
        0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01
    ))
    #expect(RecoveryLifetimeEpoch.generation(for: highBitEpoch.uuidString.lowercased()) == 0xFFFF_FFFF_FFFF)

    let recovery = RecoveryBuffer(recoveryDirectory: directory)
    #expect(try await recovery.saveCurrentLifetime(
        content: "high-bit",
        for: "high-bit-document",
        version: 1,
        epoch: highBitEpoch
    ))
    #expect(await recovery.retireWithOutcome(for: "high-bit-document", epoch: highBitEpoch).isAbsent)
    #expect(try await !(recovery.saveCurrentLifetime(
        content: "stale",
        for: "high-bit-document",
        version: 2,
        epoch: highBitEpoch
    )))
}

@Test func managedGenerationLedgerRotatesExactlyWithoutFalseRejectingNewEpochs() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let documentID = "rotation-document"
    let recovery = RecoveryBuffer(recoveryDirectory: directory)
    let first = RecoveryLifetimeEpoch.make()
    var latest = first

    for index in 0 ..< 400 {
        let epoch = index == 0 ? first : RecoveryLifetimeEpoch.make()
        latest = epoch
        #expect(try await recovery.saveCurrentLifetime(
            content: "value-\(index)",
            for: documentID,
            version: UInt(index + 1),
            epoch: epoch
        ))
        #expect(await recovery.retireWithOutcome(for: documentID, epoch: epoch).isAbsent)
    }

    let freshEpoch = RecoveryLifetimeEpoch.make()
    #expect(try await recovery.saveCurrentLifetime(
        content: "fresh",
        for: documentID,
        version: 500,
        epoch: freshEpoch
    ))
    #expect(try await recovery.load(for: documentID, epoch: freshEpoch) == "fresh")
    #expect(try await !(recovery.saveCurrentLifetime(
        content: "late",
        for: documentID,
        version: 501,
        epoch: first
    )))
    #expect(await recovery.durableOwnershipCount == 1)

    let restarted = RecoveryBuffer(recoveryDirectory: directory)
    #expect(try await !(restarted.saveCurrentLifetime(
        content: "late-restarted",
        for: documentID,
        version: 502,
        epoch: latest
    )))
    let afterRestart = RecoveryLifetimeEpoch.make()
    #expect(try await restarted.saveCurrentLifetime(
        content: "new-after-restart",
        for: documentID,
        version: 503,
        epoch: afterRestart
    ))
}

@Test func failedFencePersistenceLeavesTheSameActorRetryableAndRejectsStaleWritesAfterRestart() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let failure = LegacyRemovalFailure()
    let recovery = RecoveryBuffer(
        recoveryDirectory: directory,
        hooks: RecoveryBufferHooks(beforeMarkerWrite: { _ in try failure.failOnce() })
    )
    let epoch = UUID()

    await #expect(throws: Error.self) {
        try await recovery.saveCurrentLifetime(
            content: "first",
            for: "retryable-fence",
            version: 1,
            epoch: epoch
        )
    }
    #expect(try await recovery.saveCurrentLifetime(
        content: "retry",
        for: "retryable-fence",
        version: 1,
        epoch: epoch
    ))
    #expect(await recovery.retireWithOutcome(for: "retryable-fence", epoch: epoch).isAbsent)

    let restarted = RecoveryBuffer(recoveryDirectory: directory)
    #expect(try await !(restarted.saveCurrentLifetime(
        content: "late",
        for: "retryable-fence",
        version: 2,
        epoch: epoch
    )))
}

@Test func aSameFileSuccessorCannotHideTheLiveDraftIfItsFenceFails() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let initial = RecoveryBuffer(recoveryDirectory: directory)
    let epoch = try await initial.mintRecoveryEpoch()
    let id = "same-file"
    try #require(try await initial.saveCurrentLifetime(content: "original", for: id, version: 0, epoch: epoch))
    // The buffer first persists the validated high-water mark on load.
    let failure = LegacyRemovalFailure(skip: 1)
    let buffer = RecoveryBuffer(
        recoveryDirectory: directory,
        hooks: RecoveryBufferHooks(beforeMarkerWrite: { _ in try failure.failOnce() })
    )
    let source = FileDocument(text: "original", recoveryBuffer: buffer, documentID: id, recoveryEpoch: epoch)
    let draft = try await source.updatingText("next e\u{301}\r\n").withFreshRecoveryLifetime(preparedBy: buffer)
    await #expect(throws: Error.self) {
        try await buffer.persistSuccessor(draft, replacing: source)
    }
    let afterFailure = RecoveryBuffer(recoveryDirectory: directory)
    #expect(try await afterFailure.load(for: id, epoch: epoch) == "original")
    #expect(try await afterFailure.load(for: id) == "original")
    #expect(try await buffer.hasStagedSuccessor(draft, replacing: source))
    // Canonically equal strings with different bytes must not authorize cleanup.
    let otherBytes = draft.updatingText("next é\r\n")
    #expect(try await !(buffer.hasStagedSuccessor(otherBytes, replacing: source)))
    try #require(try await buffer.persistSuccessor(draft, replacing: source))
    #expect(try await !(buffer.hasStagedSuccessor(draft, replacing: source)))
    #expect(try await buffer.persistSuccessor(draft, replacing: source))
    let newest = try await draft.updatingText("newest").withFreshRecoveryLifetime(preparedBy: buffer)
    try #require(try await buffer.persistSuccessor(newest, replacing: draft))
    #expect(try await !(buffer.persistSuccessor(draft, replacing: source)))
    #expect(await !(source.updatingText("late").persistRecovery()))
    let fresh = RecoveryBuffer(recoveryDirectory: directory)
    let read = try await fresh.sessionDraft(for: id, epoch: epoch)
    #expect(read.content == "newest")
    #expect(read.epoch == newest.recoveryEpoch)
    #expect(try await !(fresh.saveCurrentLifetime(content: "late", for: id, version: 100, epoch: epoch)))
}

@Test func aLegacySessionAdoptsItsManagedSuccessorWithoutAPriorWrite() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let buffer = RecoveryBuffer(recoveryDirectory: directory)
    let legacy = FileDocument(text: "old", recoveryBuffer: buffer, documentID: "legacy")
    // Adopting a restored lifetime for ordinary writes cannot make it
    // a fresh successor of an unrelated session.
    let other = try await RecoveryBuffer(recoveryDirectory: directory).mintRecoveryEpoch()
    await buffer.adoptRecoveryEpoch(other)
    let borrowed = legacy.withReplacementRecoveryLifetime(other)
    #expect(try await !(buffer.persistSuccessor(borrowed, replacing: legacy)))
    let next = try await legacy.updatingText("authored").withFreshRecoveryLifetime(preparedBy: buffer)
    try #require(try await buffer.persistSuccessor(next, replacing: legacy))
    let fresh = RecoveryBuffer(recoveryDirectory: directory)
    let read = try await fresh.sessionDraft(for: legacy.id, epoch: legacy.recoveryEpoch)
    #expect(read.content == "authored")
    #expect(read.epoch == next.recoveryEpoch)
}

@Test func failedFenceLoadLeavesTheSameActorRetryable() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    // An unreadable ledger (here a directory in its place, so the read itself fails) must still fail closed and
    // leave the actor retryable. A merely CORRUPT ledger is quarantined instead (RecoveryBufferCorruptLedgerTests).
    let fenceURL = directory.appendingPathComponent("recovery-fences.json")
    try FileManager.default.createDirectory(at: fenceURL, withIntermediateDirectories: true)
    let recovery = RecoveryBuffer(recoveryDirectory: directory)

    await #expect(throws: Error.self) {
        try await recovery.save(content: "first", for: "retryable-load", version: 1, epoch: UUID())
    }
    try FileManager.default.removeItem(at: fenceURL)
    try await recovery.save(content: "retry", for: "retryable-load", version: 1, epoch: UUID())
}

@Test func durableHighWaterMintsAForwardEpochWhenTheClockWouldRegress() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    // A persisted generation just ahead of the wall clock models a clock
    // regression without exhausting the 48-bit encoding for other tests that
    // correctly share the production minting state.
    let highWater = UInt64(Date().timeIntervalSince1970 * 1000) + 60000
    let durableEpoch = managedEpoch(generation: highWater)
    let first = RecoveryBuffer(recoveryDirectory: directory)
    #expect(try await first.saveCurrentLifetime(
        content: "durable",
        for: "clock-regression",
        version: 1,
        epoch: durableEpoch
    ))

    let restarted = RecoveryBuffer(recoveryDirectory: directory)
    // `FileDocument.create` must load the persisted high-water before it
    // mints. No prior `load` call is permitted to prime this fresh buffer.
    let document = try await FileDocument.create(
        text: "new",
        recoveryBuffer: restarted,
        documentID: "clock-regression"
    )
    let minted = document.recoveryEpoch
    let mintedGeneration = try #require(RecoveryLifetimeEpoch.generation(for: minted.uuidString.lowercased()))
    #expect(mintedGeneration > highWater)
    #expect(try await restarted.saveCurrentLifetime(
        content: "new",
        for: "clock-regression",
        version: 2,
        epoch: minted
    ))
}

@Test func legacyFenceRepairPersistsTheMaximumPerDocumentHighWater() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let documentKey = String(repeating: "a", count: 64)
    var ledger = RecoveryFenceLedger()
    ledger.highestGenerationByDocument[documentKey] = 0x1234
    let fenceURL = directory.appendingPathComponent("recovery-fences.json")
    try JSONEncoder().encode(ledger).write(to: fenceURL, options: .atomic)

    let recovery = RecoveryBuffer(recoveryDirectory: directory)
    _ = try await recovery.mintRecoveryEpoch()
    let repaired = try JSONDecoder().decode(RecoveryFenceLedger.self, from: Data(contentsOf: fenceURL))
    #expect(repaired.globalHighestGeneration == 0x1234)
}

private func managedEpoch(generation: UInt64) -> UUID {
    let bytes: [UInt8] = [
        UInt8((generation >> 40) & 0xFF), UInt8((generation >> 32) & 0xFF),
        UInt8((generation >> 24) & 0xFF), UInt8((generation >> 16) & 0xFF),
        UInt8((generation >> 8) & 0xFF), UInt8(generation & 0xFF),
        0x80, 0x00, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01,
    ]
    return UUID(uuid: (
        bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
        bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
    ))
}

final class LegacyRemovalFailure: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining = 1

    init(skip: Int = 0) {
        remaining += skip
    }

    func failOnce() throws {
        lock.lock()
        defer { lock.unlock() }
        guard remaining > 0 else { return }
        remaining -= 1
        if remaining == 0 {
            throw POSIXError(.EACCES)
        }
    }
}

@Test func installationBindsDirectAndUUIDRecordsUnderTheActualDirectorySpelling() async throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? manager.removeItem(at: root) }
    let actual = root.appendingPathComponent("recovery", isDirectory: true)
    let declared = root.appendingPathComponent("Recovery", isDirectory: true)
    let backup = root.appendingPathComponent("preserved", isDirectory: true)
    let writer = RecoveryBuffer(recoveryDirectory: actual)
    try await writer.save(content: "plain", for: "first")
    let epoch = try await writer.mintRecoveryEpoch()
    try #require(try await writer.saveCurrentLifetime(content: "uuid", for: "second", version: 1, epoch: epoch))
    try manager.copyItem(at: actual, to: backup)
    let sensitive = try actual.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        .volumeSupportsCaseSensitiveNames
    let folder = sensitive == true ? actual : declared
    try #require(PhysicalFileIdentity.matches(actual, folder))
    let reader = RecoveryBuffer(recoveryDirectory: folder)
    #expect(try await reader.installationUsesDirectKey(for: "first"))
    #expect(try await !reader.installationUsesDirectKey(for: "second"))
    let selected = try await reader.installationEpochCopy(for: "second", preserved: backup)
    #expect(selected?.text == "uuid")
    #expect(selected?.moved == nil)
    try Data("unrelated".utf8).write(to: folder.appendingPathComponent("alias.recovery.md"))
    #expect(try await !reader.installationUsesDirectKey(for: "alias"))
}
