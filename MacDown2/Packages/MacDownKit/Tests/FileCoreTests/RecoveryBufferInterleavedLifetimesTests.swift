@testable import FileCore
import Foundation
import Testing

/// Two live documents are minted lifetimes in one order but first persist in the
/// other: neither may be refused recovery because of the other's generation.
struct RecoveryBufferInterleavedLifetimesTests {
    private func makeBuffer() -> (RecoveryBuffer, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (RecoveryBuffer(recoveryDirectory: directory), directory)
    }

    @Test(arguments: [false, true])
    func theFirstDraftAfterTwoCleanMovesRemainsReadableFromThePublishedPath(confirmed: Bool) async throws {
        let (buffer, directory) = makeBuffer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try await FileDocument.create(
            fileURL: directory.appendingPathComponent("A"),
            recoveryBuffer: buffer
        )
        let second = try await first.renamed(to: directory.appendingPathComponent("B"), preparedBy: buffer)
        if confirmed {
            try #require(await buffer.acknowledgeMigration(
                from: first.id, sourceEpoch: first.recoveryEpoch,
                to: second.id, destinationEpoch: second.recoveryEpoch
            ).isAbsent)
        }
        let third = try await second.renamed(to: directory.appendingPathComponent("C"), preparedBy: buffer)
        #expect(try await buffer.pendingMigrations().isEmpty)
        #expect(try await buffer.load(for: third.id, epoch: third.recoveryEpoch) == nil)
        let edit = third.edited(text: "\u{212B} café\r\n")
        try #require(await edit.persistRecovery())
        let last = edit.edited(text: "\u{00C5} cafe\u{301}\r\n")
        try #require(await last.persistRecovery())
        #expect(await !edit.persistRecovery())
        let reader = RecoveryBuffer(recoveryDirectory: directory)
        for path in [first, second, third] {
            let recovered = try await reader.load(for: path.id, epoch: path.recoveryEpoch)
            if confirmed, path.id == first.id {
                #expect(recovered == nil)
            } else {
                #expect(recovered?.isExactlyEqual(to: last.text) == true)
            }
        }
    }

    @Test func reopeningTheSourceSeparatelyDoesNotBlockTheMovedDraft() async throws {
        let (buffer, directory) = makeBuffer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let oldURL = directory.appendingPathComponent("previous")
        let old = try await FileDocument.create(fileURL: oldURL, recoveryBuffer: buffer)
        let moved = try await old.renamed(to: directory.appendingPathComponent("next"), preparedBy: buffer)
        let other = try await FileDocument.create(fileURL: oldURL, recoveryBuffer: buffer).edited(text: "new owner")
        try #require(await other.persistRecovery())
        let edit = moved.edited(text: "moved draft")
        #expect(await edit.persistRecovery())

        let reader = RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await reader.load(for: other.id, epoch: other.recoveryEpoch) == "new owner")
        #expect(try await reader.load(for: edit.id, epoch: edit.recoveryEpoch) == "moved draft")
        #expect(try await reader.load(for: old.id, epoch: old.recoveryEpoch) == "moved draft")
        #expect(await !old.edited(text: "late").persistRecovery())
        #expect(await other.edited(text: "another edit").persistRecovery())
    }

    @Test(arguments: [false, true])
    func equalNewBytesWithoutTheOldSessionsRedirectAreNotADurableHandoff(reopened: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let failure = LegacyRemovalFailure()
        let buffer = RecoveryBuffer(recoveryDirectory: directory, beforeSourceRemoval: { _ in try failure.failOnce() })
        let first = try await FileDocument.create(
            fileURL: directory.appendingPathComponent("old"), text: "prior", recoveryBuffer: buffer
        )
        try #require(await first.persistRecovery())
        let second = try await first.renamed(to: directory.appendingPathComponent("new"), preparedBy: buffer)
        let edit = second.edited(text: "after")
        #expect(await !edit.persistRecovery())
        let reader = RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await reader.load(for: first.id, epoch: first.recoveryEpoch) == "prior")
        #expect(try await reader.load(for: edit.id, epoch: edit.recoveryEpoch) == "after")
        if reopened {
            let other = try await FileDocument.create(fileURL: second.fileURL, recoveryBuffer: buffer)
                .edited(text: "independent")
            try #require(await other.persistRecovery())
            #expect(await !edit.persistRecovery())
            let restarted = RecoveryBuffer(recoveryDirectory: directory)
            #expect(try await restarted.load(for: first.id, epoch: first.recoveryEpoch) == "prior")
            #expect(try await restarted.load(for: other.id, epoch: other.recoveryEpoch) == "independent")
            #expect(try await restarted.pendingMigrations().isEmpty)
            return
        }
        try #require(await edit.persistRecovery())
        let restarted = RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await restarted.load(for: first.id, epoch: first.recoveryEpoch) == "after")
        #expect(await !first.edited(text: "stale").persistRecovery())
    }

    @Test(arguments: [false, true], ["live", "restored", "restored after Finder moved the file"])
    func renamingBackToASavedPathKeepsItsNewDraftReachable(confirmed: Bool, origin: String) async throws {
        let (initial, directory) = makeBuffer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = directory.appendingPathComponent("A")
        var first = try await FileDocument.create(fileURL: original, text: "saved", recoveryBuffer: initial)
        try #require(await first.persistRecovery())
        try #require(await initial.removeWithOutcome(
            for: first.id, version: first.mutationGeneration, epoch: first.recoveryEpoch
        ).isAbsent)
        let buffer = origin == "live" ? initial : RecoveryBuffer(recoveryDirectory: directory)
        if origin != "live" {
            await buffer.adoptRecoveryEpoch(first.recoveryEpoch)
            first = FileDocument(fileURL: original, text: "saved",
                                 recoveryBuffer: buffer, recoveryEpoch: first.recoveryEpoch)
        }
        let second = try await first.renamed(to: directory.appendingPathComponent("B"), preparedBy: buffer)
        if origin == "restored after Finder moved the file" {
            try #require(await buffer.removeWithOutcome(
                for: first.id, version: second.mutationGeneration, epoch: first.recoveryEpoch
            ).isAbsent)
        }
        if confirmed {
            try #require(await buffer.acknowledgeMigration(
                from: first.id, sourceEpoch: first.recoveryEpoch,
                to: second.id, destinationEpoch: second.recoveryEpoch
            ).isAbsent)
        }
        let back = try await second.renamed(to: original, preparedBy: buffer).edited(text: "new")
        #expect(await back.persistRecovery())
        let reader = RecoveryBuffer(recoveryDirectory: directory)
        for path in [first, second, back] {
            let expected: String? = path.id == first.id && path.recoveryEpoch == first.recoveryEpoch && confirmed
                ? nil : "new"
            #expect(try await reader.load(for: path.id, epoch: path.recoveryEpoch) == expected)
        }
        #expect(await !first.edited(text: "delayed").persistRecovery())
    }

    @Test func anOlderMintedLifetimeOfAnotherDocumentCanStillPersist() async throws {
        let (buffer, directory) = makeBuffer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try await buffer.mintRecoveryEpoch()
        let second = try await buffer.mintRecoveryEpoch()

        // The newer-minted document persists first...
        #expect(try await buffer.saveCurrentLifetime(content: "u", for: "untitled-2", version: 1, epoch: second))
        // ...the older-minted, different document must still be secured.
        #expect(try await buffer.saveCurrentLifetime(content: "f", for: "file:///f.md", version: 1, epoch: first))
        #expect(try await buffer.load(for: "file:///f.md", epoch: first) == "f")
        #expect(try await buffer.load(for: "untitled-2", epoch: second) == "u")
    }

    @Test func aRetiredOlderLifetimeIsStillRefused() async throws {
        let (buffer, directory) = makeBuffer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let older = try await buffer.mintRecoveryEpoch()
        let newer = try await buffer.mintRecoveryEpoch()
        #expect(try await buffer.saveCurrentLifetime(content: "n", for: "doc-b", version: 1, epoch: newer))

        _ = await buffer.retireWithOutcome(for: "doc-a", epoch: older)

        #expect(try await !buffer.saveCurrentLifetime(content: "late", for: "doc-a", version: 1, epoch: older))
    }

    @Test func aLateFirstWriteFromALegacyLifetimeCannotHideAManagedDraft() async throws {
        let (buffer, directory) = makeBuffer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let legacy = try #require(UUID(uuidString: "00000000-0000-4000-8000-000000000001"))
        let managed = try await buffer.mintRecoveryEpoch()
        try #require(try await buffer.saveCurrentLifetime(
            content: "live draft", for: "conflict", version: 3, epoch: managed
        ))

        // A delayed first persist from a restored document can arrive after
        // the live document's replacement lifetime claims durable ownership.
        #expect(try await !buffer.saveCurrentLifetime(
            content: "old draft", for: "conflict", version: 2, epoch: legacy
        ))
        #expect(try await buffer.load(for: "conflict", epoch: managed) == "live draft")
        let reopened = RecoveryBuffer(recoveryDirectory: directory)
        #expect(try await reopened.load(for: "conflict", epoch: managed) == "live draft")

        // The fence is per document. A legacy session may still own another file.
        #expect(try await reopened.saveCurrentLifetime(
            content: "legacy draft", for: "other-document", version: 1, epoch: legacy
        ))
    }

    @Test func aRestoredLifetimeMustBeAdoptedToOutliveANewerDocumentsFirstPersist() async throws {
        let (buffer, directory) = makeBuffer()
        defer { try? FileManager.default.removeItem(at: directory) }
        // Epochs as read back from a saved session: not minted by this process.
        let restored = RecoveryLifetimeEpoch.make()
        let newer = try await buffer.mintRecoveryEpoch()
        #expect(try await buffer.saveCurrentLifetime(content: "n", for: "doc-b", version: 1, epoch: newer))

        await buffer.adoptRecoveryEpoch(restored)

        #expect(try await buffer.saveCurrentLifetime(content: "r", for: "doc-a", version: 1, epoch: restored))
    }

    private func restartedBuffer(_ directory: URL, failingAfterWrite: Bool) async throws -> RecoveryBuffer {
        let failure = LegacyRemovalFailure()
        let hooks = RecoveryBufferHooks(beforeMarkerWrite: { _ in
            guard failingAfterWrite else { return }
            let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            if files.filter({ $0.hasSuffix(".recovery.md") }).count == 2 {
                try failure.failOnce()
            }
        })
        let buffer = RecoveryBuffer(recoveryDirectory: directory, hooks: hooks)
        // Complete the ordinary launch-time high-water repair first.
        _ = try await buffer.pendingMigrations()
        return buffer
    }

    @Test(arguments: ["save", "other owner", "new destination edit", "ledger failure"])
    func rescuedDraftNeverClaimsAnotherDocumentsCopy(_ scenario: String) async throws {
        let (buffer, directory) = makeBuffer()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try await buffer.mintRecoveryEpoch()
        let dest = try await buffer.mintRecoveryEpoch()
        let original = "draft e\u{301}\r\n"
        try #require(try await buffer.saveCurrentLifetime(content: original, for: "A", version: 1, epoch: source))
        try #require(await buffer.migrateWithOutcome(
            from: "A", to: "B", content: original, version: 2,
            sourceEpoch: source, destinationEpoch: dest
        ).isComplete)
        let restarted = try await restartedBuffer(directory, failingAfterWrite: scenario == "ledger failure")
        let ledger = await restarted.recoveryFenceURL
        let before = try Data(contentsOf: ledger)
        let epoch = try #require(try await restarted.sessionDraft(for: "A", epoch: source).epoch)
        #expect(epoch != source && epoch != dest)
        #expect(try Data(contentsOf: ledger) == before)
        #expect(try await restarted.load(for: "A", epoch: epoch) == nil)
        #expect(try await !restarted.saveCurrentLifetime(content: "wrong", for: "B", version: 3, epoch: epoch))

        let other = try await restarted.mintRecoveryEpoch()
        if scenario == "other owner" {
            try #require(try await restarted.saveCurrentLifetime(content: "own", for: "A", version: 1, epoch: other))
        } else if scenario == "new destination edit" {
            let wrote = try await restarted.saveCurrentLifetime(content: "new", for: "B", version: 3, epoch: dest)
            try #require(wrote)
        }
        if scenario == "ledger failure" {
            await #expect(throws: Error.self) {
                try await restarted.saveCurrentLifetime(content: "rescued", for: "A", version: 3, epoch: epoch)
            }
            #expect(try await restarted.load(for: "A", epoch: epoch) == nil)
        } else {
            let saved = try await restarted.saveCurrentLifetime(content: "rescued", for: "A", version: 3, epoch: epoch)
            #expect(saved == (scenario == "save"))
        }
        let next = RecoveryBuffer(recoveryDirectory: directory)
        let expected = scenario == "new destination edit" ? "new" : original
        #expect(try await next.load(for: "B", epoch: dest)?.isExactlyEqual(to: expected) == true)
        #expect(try await next.load(for: "A", epoch: source) == (scenario == "save" ? "rescued" : expected))
        if scenario == "ledger failure" {
            #expect(try await next.load(for: "A", epoch: epoch) == nil)
            #expect(try await next.load(for: "A") == nil)
            #expect(try await restarted.saveCurrentLifetime(content: "retry", for: "A", version: 4, epoch: epoch))
            let afterRetry = RecoveryBuffer(recoveryDirectory: directory)
            #expect(try await afterRetry.load(for: "A", epoch: source) == "retry")
            #expect(try await afterRetry.load(for: "B", epoch: dest)?.isExactlyEqual(to: original) == true)
        }
        if scenario == "other owner" {
            #expect(try await next.load(for: "A", epoch: other) == "own")
        }
    }
}
