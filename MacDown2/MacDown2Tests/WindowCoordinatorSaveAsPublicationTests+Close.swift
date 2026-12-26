import AppKit
import FileCore
import FileTree
@testable import MacDown2
import Testing
@testable import Workspace

extension WindowCoordinatorSaveAsPublicationTests {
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
        try await model.saveAs(to: destination, expecting: document)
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
        #expect(!manager.fileExists(atPath: moved.path))
        #expect(!owner.model.hasPendingRecoveryCleanup)
        #expect(try Data(contentsOf: destination) == Data(original.text.utf8))
    }
}
