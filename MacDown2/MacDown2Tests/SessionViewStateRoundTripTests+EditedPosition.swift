import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    /// Drive the post-Undo and post-Redo states through the real editor and
    /// the controller's document observation. No Quit or manual save intervenes.
    @Test func redoRefreshesThePrimarySelectionInAnAlreadyDirtyDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = MemorySessionStore()
        let coordinator = try coordinatorWithOneTab(sessions: sessions, directory: directory)
        try await settleInitialMonitoring(of: coordinator)
        let controller = try #require(coordinator.controllers.first)
        let tabID = try #require(controller.model.tabStore.activeTabID)
        let system = try #require(controller.editorStore.existingSystem(for: tabID.uuidString))
        func apply(_ text: String, _ range: NSRange) {
            system.setText(text)
            system.selectionSet = EditorSelectionSet(single: range)
            controller.model.tabStore.updateActiveDocument { $0.edited(text: text) }
            controller.updateTitleAndEditedState()
        }

        apply("he llo", NSRange(location: 2, length: 1))
        await coordinator.awaitScheduledSessionSaveForTesting()
        try #require(sessions.session?.tabs.first?.cursorPosition == 2)
        try #require(sessions.session?.tabs.first?.selectionLength == 1)
        let before = sessions.publicationCount
        apply("hello", NSRange(location: 5, length: 0))
        await coordinator.awaitScheduledSessionSaveForTesting()
        let document = try #require(controller.model.activeDocument)
        #expect(document.state == .dirty)
        let record = try #require(sessions.session?.tabs.first)
        #expect(record.cursorPosition == 5)
        #expect(record.selectionLength == 0)
        #expect(record.documentRecoveryEpoch == document.recoveryEpoch)
        #expect(sessions.publicationCount == before + 1)
        let text = try await document.recoveryBuffer.load(for: document.id, epoch: document.recoveryEpoch)
        #expect(text?.isExactlyEqual(to: "hello") == true)

        controller.updateTitleAndEditedState()
        #expect(coordinator.saveTask == nil)
    }
}
