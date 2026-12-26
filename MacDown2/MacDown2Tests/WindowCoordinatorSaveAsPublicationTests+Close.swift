import AppKit
import FileCore
import FileTree
@testable import MacDown2
import Testing
import Workspace

extension WindowCoordinatorSaveAsPublicationTests {
    @Test func refusedSaveAsSessionKeepsTheCloseSheetOwnerUntilRetry() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A", panel: FakeFilePanelProvider())
        let owner = try #require(fixture.coordinator.controllers.first)
        let destination = fixture.url("B")
        try await model.saveAs(to: destination, expecting: #require(model.activeDocument))
        try #require(model.activeDocument?.state == .clean)
        try #require(model.awaitsPublicationOfLiveDestination)

        await owner.closeIfSaved()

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
        await owner.closeIfSaved()
        #expect(fixture.coordinator.controllers.isEmpty)
    }

    @Test func secondCloseCannotRetireTheWindowDuringPublication() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A", panel: FakeFilePanelProvider())
        let owner = try #require(fixture.coordinator.controllers.first)
        let window = try #require(owner.window)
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
            await owner.closeIfSaved()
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
    }
}
