import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    @Test("A legacy deep scroll survives first display of an inactive tab", arguments: [false, true])
    func groupingKeepsLegacyPosition(reload: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("legacy.md")
        let body = String(repeating: "Row 1 🐈\r\n", count: 12000)
        try Data(body.utf8).write(to: url)
        let records = try groupedDocuments(in: directory)
        let deep = TabRecord(id: UUID(), fileURL: url, isPinned: false, cursorPosition: 4, selectionLength: 1,
                             scrollOffset: 100_000, previewLayout: .editorOnly)
        let sessions = MemorySessionStore()
        sessions.session = WorkspaceSession(tabs: [records[0], deep], activeTabID: records[0].id)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
        NSApp.activate()
        defer {
            for controller in coordinator.controllers.reversed() {
                MathPreviewLiveSourceTests.dispose(.init(coordinator: coordinator, controller: controller,
                                                         tabID: controller.model.tabStore.activeTabID ?? UUID()))
            }
        }
        await coordinator.restoreSession(createsUntitledWhenEmpty: false)
        let owner = try #require(coordinator.controllers.last)
        let window = try #require(owner.window)
        let editor = try #require(owner.editorStore.existingSystem(for: deep.id.uuidString))
        try #require(editor.textView.window == nil)
        if reload {
            await owner.externalFileController.bindTask?.value
            try await replaceWhileHidden(in: owner, url: url, editor: editor)
        }
        #expect(editor.scrollOffset == 100_000)
        window.tabGroup?.selectedWindow = window
        try await settleReadingWindow(window, editor)
        let clip = try #require(editor.textView.enclosingScrollView?.contentView)
        try #require(editor.textView.frame.height - clip.bounds.height > 100_000)
        #expect(abs(editor.scrollOffset - 100_000) < 1)
        #expect(editor.selectedRange == NSRange(location: 4, length: 1))
        #expect(try Data(contentsOf: url) == Data(editor.text.utf8))
    }
}
