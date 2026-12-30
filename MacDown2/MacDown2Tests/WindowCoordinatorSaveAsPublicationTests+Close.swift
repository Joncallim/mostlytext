import AppKit
import FileCore
import FileTree
@testable import MacDown2
import Testing
@testable import Workspace

extension WindowCoordinatorSaveAsPublicationTests {
    @Test func deliberatelyClosingTheLastCleanWindowPublishesAnEmptySession() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        _ = try fixture.openDraft("A", clean: true)
        fixture.sessions.acceptsWrites = true
        try #require(await fixture.coordinator.saveSession())
        try #require(fixture.sessions.loadSession()?.tabs.count == 1)
        let owner = try #require(fixture.coordinator.controllers.first)
        defer { owner.close() }
        fixture.coordinator.removeController(owner)
        await fixture.coordinator.awaitScheduledSessionSaveForTesting()
        #expect(fixture.sessions.emptyWrites == 1)
        #expect(fixture.sessions.loadSession()?.tabs.isEmpty == true)
    }

    @Test func refusedSaveAsSessionKeepsTheCloseSheetOwnerUntilRetry() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A", panel: FakeFilePanelProvider())
        let owner = try #require(fixture.coordinator.controllers.first)
        let tabID = try #require(model.tabStore.activeTabID)
        let destination = fixture.url("B")
        try await model.saveAs(to: destination, expecting: #require(model.activeDocument))
        try #require(model.activeDocument?.state == .clean)
        try #require(model.awaitsPublicationOfLiveDestination)

        await owner.closeIfSaved(in: tabID)

        #expect(!model.canClose)
        #expect(!owner.isClosed)
        #expect(try Data(contentsOf: destination) == Data(WindowSessionFixture.draft.utf8))
        #expect(try Data(contentsOf: fixture.url("A")) == Data("disk".utf8))
        try #require(fixture.coordinator.controllers.first === owner)
        fixture.sessions.acceptsWrites = true
        await model.retryRecoveryCleanup()
        try #require(!model.hasPendingRecoveryCleanup)
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == destination)
        #expect(model.canClose)
        await owner.closeIfSaved(in: tabID)
        #expect(fixture.coordinator.controllers.isEmpty)
    }

    @Test func secondCloseCannotRetireTheWindowDuringPublication() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A", panel: FakeFilePanelProvider())
        let owner = try #require(fixture.coordinator.controllers.first)
        let window = try #require(owner.window)
        let tabID = try #require(model.tabStore.activeTabID)
        let destination = fixture.url("B")
        let document = try #require(model.activeDocument)
        let admission = try #require(model.reserveSaveAs(for: document))
        #expect(!model.canClose)
        model.finishSaveAs(admission)
        #expect(model.canClose)
        fixture.sessions.acceptsWrites = true
        let coordinator = fixture.coordinator
        var reached = false
        coordinator.afterSessionRecoveryPersisted = { [weak coordinator, weak owner] in
            guard !reached, let owner, owner.model.activeDocument?.fileURL == destination else { return }
            reached = true
            coordinator?.afterSessionRecoveryPersisted = nil
            #expect(owner.model.isSavingActiveDocument)
            #expect(!owner.model.hasPendingRecoveryCleanup)
            #expect(!owner.model.canClose)
            #expect(!owner.windowShouldClose(window))
            await owner.closeIfSaved(in: tabID)
            #expect(!owner.isClosed)
        }
        defer { coordinator.afterSessionRecoveryPersisted = nil }
        await model.saveAs(to: destination, expecting: document)
        #expect(reached)
        #expect(coordinator.controllers.first === owner)
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == destination)
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(model.canClose)
    }

    @Test(arguments: [false, true], [false, true])
    func pendingDestinationBlocksMovesThroughLinkedParents(folder: Bool, savedThroughLink: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        let directory = fixture.directory.appendingPathComponent("physical")
        let linked = fixture.directory.appendingPathComponent("alias")
        let manager = FileManager.default
        try manager.createDirectory(at: directory.appendingPathComponent("child"), withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: linked, withDestinationURL: directory)
        let saved = (savedThroughLink ? linked : directory).appendingPathComponent("child/B.md")
        let other = (savedThroughLink ? directory : linked).appendingPathComponent("child/B.md")
        try await model.saveAs(to: saved, expecting: #require(model.activeDocument))
        try #require(model.hasPendingRecoveryCleanup)
        try #require(model.activeDocument?.fileURL == saved)
        let source = folder ? other.deletingLastPathComponent() : other
        let sibling = other.deletingLastPathComponent().appendingPathComponent("sibling.md")
        try manager.linkItem(at: saved, to: sibling)
        let finalLink = directory.appendingPathComponent("link.md")
        try manager.createSymbolicLink(at: finalLink, withDestinationURL: saved)
        _ = try SidebarMove(from: finalLink, coordinator: fixture.coordinator)
        _ = try SidebarMove(from: sibling, coordinator: fixture.coordinator)
        _ = try SidebarMove(from: fixture.url("A"), coordinator: fixture.coordinator)

        #expect(throws: FileTreeOperationError.staleOperation) {
            _ = try SidebarMove(from: source, coordinator: fixture.coordinator)
        }
        #expect(try Data(contentsOf: other) == Data(WindowSessionFixture.draft.utf8))
        fixture.sessions.acceptsWrites = true
        await model.retryRecoveryCleanup()
        try #require(!model.hasPendingRecoveryCleanup)
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == saved)
        let move = try SidebarMove(from: source, coordinator: fixture.coordinator)
        let destination = fixture.directory.appendingPathComponent(folder ? "moved" : "moved.md", isDirectory: folder)
        try await move.perform {
            try manager.moveItem(at: source, to: destination)
            return FileTreeOperationResult(url: destination, isCurrent: true)
        }
        let moved = folder ? destination.appendingPathComponent("B.md") : destination
        #expect(model.activeDocument?.fileURL == moved)
        #expect(try Data(contentsOf: moved) == Data(WindowSessionFixture.draft.utf8))
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == moved)
    }

    @Test func sidebarRechecksANewlyAdoptedDestinationBeforeTouchingDisk() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let directory = fixture.directory.appendingPathComponent("physical")
        let linked = fixture.directory.appendingPathComponent("linked")
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: linked, withDestinationURL: directory)
        let move = try SidebarMove(from: directory, coordinator: fixture.coordinator)
        let model = try fixture.openDraft("A")
        let destination = linked.appendingPathComponent("B.md")
        try await model.saveAs(to: destination, expecting: #require(model.activeDocument))
        try #require(model.hasPendingRecoveryCleanup)
        await #expect(throws: FileTreeOperationError.staleOperation) {
            try await move.perform {
                Issue.record("Unpublished destination reached disk mutation")
                return FileTreeOperationResult(url: destination, isCurrent: false)
            }
        }
        #expect(try Data(contentsOf: destination) == Data(WindowSessionFixture.draft.utf8))
    }
}

extension CommandStdinIntegrationTests {
    @Test(arguments: [false, true], [false, true])
    func movingAnUnadoptedSaveAsDestinationIsRefused(folder: Bool, preparedBeforeSave: Bool) async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let coordinator = fixture.coordinator
        let owner = try await draft(in: fixture)
        let original = try #require(owner.model.activeDocument)
        let manager = FileManager.default
        let base = fixture.directory.appendingPathComponent("root")
        let linked = fixture.directory.appendingPathComponent("linked")
        let parent = base.appendingPathComponent("inner")
        try manager.createDirectory(at: parent, withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: linked, withDestinationURL: base)
        let destination = linked.appendingPathComponent("inner/B.md")
        let source = folder ? parent : parent.appendingPathComponent("B.md")
        try Data("old".utf8).write(to: destination)
        let moved = fixture.directory.appendingPathComponent(folder ? "moved" : "moved.md", isDirectory: folder)
        let prepared = preparedBeforeSave ? try SidebarMove(from: source, coordinator: coordinator) : nil
        let gate = Gate()
        defer { gate.release() }
        owner.model.onSaveAsRecoveryFinalized = { await gate.pass() }
        let save = Task { @MainActor in await owner.model.saveAs(to: destination, expecting: original) }
        try await wait { gate.entered }
        try #require(try Data(contentsOf: destination) == Data(original.text.utf8))
        try #require(owner.model.activeDocument?.fileURL == nil)
        try #require(coordinator.documentHandoffs.contains(destination))

        await #expect(throws: FileTreeOperationError.staleOperation) {
            let move = try prepared ?? SidebarMove(from: source, coordinator: coordinator)
            try await move.perform {
                try manager.moveItem(at: source, to: moved)
                return FileTreeOperationResult(url: moved, isCurrent: true)
            }
        }
        gate.release()
        await save.value
        #expect(owner.model.activeDocument?.fileURL == destination)
        let record = try #require(fixture.store.loadSession()?.tabs.first)
        #expect(record.fileURL == destination)
        #expect(record.documentRecoveryEpoch == owner.model.activeDocument?.recoveryEpoch)
        #expect(!manager.fileExists(atPath: moved.path))
        #expect(!owner.model.hasPendingRecoveryCleanup)
        #expect(try Data(contentsOf: destination) == Data(original.text.utf8))
    }
}

extension WindowCoordinatorSaveAsPublicationTests {
    @Test func directoryMoveBlocksACrossingWriteAndReleasesAfterFailure() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        let parent = fixture.directory.appendingPathComponent("parent")
        let linked = fixture.directory.appendingPathComponent("linked")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: parent)
        let destination = linked.appendingPathComponent("B.md")
        let move = try SidebarMove(from: parent, coordinator: fixture.coordinator)
        let original = try #require(model.activeDocument)
        fixture.sessions.acceptsWrites = true
        await #expect(throws: FileTreeOperationError.staleOperation) {
            try await move.perform {
                await model.saveAs(to: destination, expecting: original)
                #expect(!FileManager.default.fileExists(atPath: destination.path))
                #expect(model.activeDocument?.fileURL == original.fileURL)
                #expect(model.lastError != nil)
                throw FileTreeOperationError.staleOperation
            }
        }
        await model.saveAs(to: destination, expecting: original)
        #expect(model.activeDocument?.fileURL == destination)
        #expect(try Data(contentsOf: destination) == Data(WindowSessionFixture.draft.utf8))
    }

    @Test func interruptedAdoptionKeepsTheDestinationUntilRetry() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        let source = try #require(model.activeDocument)
        let parent = fixture.directory.appendingPathComponent("folder")
        let destination = parent.appendingPathComponent("B.md")
        let recovery = fixture.directory.appendingPathComponent("Recovery")
        let parked = fixture.directory.appendingPathComponent("parked")
        let manager = FileManager.default
        try manager.createDirectory(at: parent, withIntermediateDirectories: false)
        try #require(await source.persistRecovery())
        let draft = "typed during Save As\r\n"
        model.onSaveAsRecoveryFinalized = { [weak model] in
            model?.tabStore.updateActiveDocument { $0.updatingText(draft) }
            do {
                try manager.moveItem(at: recovery, to: parked)
                try Data().write(to: recovery)
            } catch {
                Issue.record(error)
            }
        }
        fixture.sessions.acceptsWrites = true
        await model.saveAs(to: destination, expecting: source)
        try manager.removeItem(at: recovery)
        try manager.moveItem(at: parked, to: recovery)
        try #require(model.activeDocument?.fileURL == source.fileURL)
        try #require(!fixture.coordinator.documentHandoffs.contains(destination))
        try #require(model.pendingSaveAsDestinations.contains(destination))
        for url in [destination, parent] {
            #expect(throws: FileTreeOperationError.staleOperation) {
                _ = try SidebarMove(from: url, coordinator: fixture.coordinator)
            }
        }
        await model.retryRecoveryCleanup()
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(model.activeDocument?.fileURL == destination)
        #expect(model.activeDocument?.text.isExactlyEqual(to: draft) == true)
        #expect(try Data(contentsOf: destination) == Data(WindowSessionFixture.draft.utf8))
        try await fixture.expectRestoredDraft(draft)
    }
}

extension WindowCoordinatorSaveAsPublicationTests {
    @Test(arguments: [false, true])
    func quitCannotConfirmAPathWhileFinderAdoptionIsPending(duringQuit: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let coordinator = fixture.coordinator
        let owner = try await fixture.openForFinderMove(clean: true)
        let observer = owner.externalFileController
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.url("B")
        try FileManager.default.moveItem(at: fixture.url("A"), to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        let prepared = AsyncStream<Void>.makeStream()
        let release = AsyncStream<Void>.makeStream()
        var move: Task<Void, Never>?
        let start: @MainActor () async -> Void = {
            observer.onInitialMoveRecoveryPrepared = {
                prepared.continuation.finish()
                for await _ in release.stream {}
            }
            move = Task { @MainActor in
                defer { prepared.continuation.finish() }
                await observer.applyMove(snapshot, to: source, model: owner.model)
            }
            for await _ in prepared.stream {}
        }
        if duringQuit {
            coordinator.afterSessionRecoveryPersisted = {
                coordinator.afterSessionRecoveryPersisted = nil
                await start()
            }
        } else {
            await start()
        }
        let writes = fixture.sessions.attemptedURLs.count
        let result = await coordinator.saveSessionForTermination()
        #expect(observer.pendingMove != nil)
        #expect(!result.persisted)
        #expect(fixture.sessions.attemptedURLs.count == writes)
        if result.persisted {
            await fixture.expectFinderRestart(clean: true)
        }
        observer.onInitialMoveRecoveryPrepared = nil
        release.continuation.finish()
        await move?.value
        try #require(owner.model.activeDocument?.fileURL == destination)
        try #require(fixture.sessions.loadSession()?.tabs.first?.fileURL == destination)
        try #require(await coordinator.saveSessionForTermination().persisted)
        await fixture.expectFinderRestart(clean: true)
        #expect(try Data(contentsOf: destination) == Data("disk".utf8))
    }

    @Test(arguments: [false, true])
    func quitKeepsTheExactFinderRecoveryRetry(clean: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let executor = FailFirstMoveMigrationExecutor(failRemoval: clean)
        let owner = try await fixture.openForFinderMove(clean: clean, executor: executor)
        let observer = owner.externalFileController
        let source = try #require(owner.model.activeDocument)
        let destination = fixture.url("B")
        try FileManager.default.moveItem(at: fixture.url("A"), to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        await observer.applyMove(snapshot, to: source, model: owner.model)
        try #require(observer.recoveryRetryKind == (clean ? .remove : .migrate))
        try #require(observer.preparingMoveGeneration == nil)
        let writes = fixture.sessions.attemptedURLs.count
        let result = await fixture.coordinator.saveSessionForTermination()
        if case let .pendingRecoveryCleanup(target) = result {
            #expect(target === owner)
        } else {
            Issue.record("Quit must keep the Finder move's recovery owner")
        }
        #expect(!result.persisted)
        #expect(fixture.sessions.attemptedURLs.count == writes)
        if result.persisted {
            await fixture.expectFinderRestart(clean: clean)
        }
        observer.retryRecoveryCleanup()
        await observer.drainRecovery()
        #expect(observer.recoveryRetryKind == nil)
        #expect(observer.pendingMove == nil)
        try #require(owner.model.activeDocument?.fileURL == destination)
        try #require(await fixture.coordinator.saveSessionForTermination().persisted)
        await fixture.expectFinderRestart(clean: clean)
        #expect(try Data(contentsOf: destination) == Data("disk".utf8))
    }

    @Test func quitRetryCannotAcceptADifferentFinderMove() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let executor = FailFirstMoveMigrationExecutor(failRemoval: true)
        let owner = try await fixture.openForFinderMove(clean: true, executor: executor)
        let observer = owner.externalFileController
        let coordinator = fixture.coordinator
        var previous: (@MainActor () async -> Void)?
        for name in ["B", "C"] {
            let source = try #require(owner.model.activeDocument)
            let url = try #require(source.fileURL)
            await observer.bindTask?.value
            await observer.monitor.cancel()
            await executor.failNextRemoval()
            let destination = fixture.url(name)
            try FileManager.default.moveItem(at: url, to: destination)
            let snapshot = try source.fileStore.readSnapshot(from: destination)
            await observer.applyMove(snapshot, to: source, model: owner.model)
            guard case let .pendingRecoveryCleanup(target) = await coordinator.saveSessionForTermination() else {
                Issue.record("Quit lost the retry while the move was pending")
                return
            }
            try #require(target === owner)
            let retry = coordinator.terminationRecoveryRetry(for: target)
            await previous?()
            try #require(owner.model.activeDocument?.fileURL == url)
            try #require(observer.recoveryRetryKind == .remove)
            await retry()
            try #require(observer.recoveryRetryKind == nil)
            try #require(owner.model.activeDocument?.fileURL == destination)
            try #require(await coordinator.saveSessionForTermination().persisted)
            #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == destination)
            #expect(try Data(contentsOf: destination) == Data("disk".utf8))
            previous = retry
        }
    }
}
