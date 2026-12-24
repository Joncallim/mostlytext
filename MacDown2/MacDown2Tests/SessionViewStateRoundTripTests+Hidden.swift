import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    enum FirstDisplay: CaseIterable { case active, hidden, formatterBefore, formatterDuring, formatterBurst, returnToTop
    }

    @Test("A legacy deep scroll survives first display", arguments: FirstDisplay.allCases)
    func groupingKeepsLegacyPosition(_ visit: FirstDisplay) async throws {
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
        sessions.session = WorkspaceSession(
            tabs: [records[0], deep],
            activeTabID: visit == .active ? deep.id : records[0].id
        )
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
        if visit != .active {
            try #require(editor.textView.window == nil)
            await owner.externalFileController.bindTask?.value
            if visit == .formatterBefore {
                try await replaceWhileHidden(in: owner, url: url, editor: editor)
            }
            #expect(editor.scrollOffset == 100_000)
            window.tabGroup?.selectedWindow = window
            if [.formatterDuring, .formatterBurst, .returnToTop].contains(visit) {
                try reloadBeforeLayout(body: body, in: owner, url: url, editor: editor, visit: visit)
            }
        }
        try await settleReadingWindow(window, editor)
        let clip = try #require(editor.textView.enclosingScrollView?.contentView)
        try #require(editor.textView.frame.height - clip.bounds.height > 100_000)
        let expected: CGFloat = visit == .returnToTop ? 0 : 100_000
        #expect(abs(editor.scrollOffset - expected) < 1)
        #expect(editor.selectedRange == NSRange(location: 4, length: 1))
        #expect(try Data(contentsOf: url) == Data(editor.text.utf8))
        #expect(owner.model.activeDocument?.state == .clean)
    }

    private func reloadBeforeLayout(body: String, in owner: WindowController,
                                    url: URL, editor: EditorTextSystem, visit: FirstDisplay) throws {
        try #require(editor.textView.window === owner.window && editor.isRestoringReadingPosition)
        for pass in 1 ... (visit == .formatterDuring ? 1 : 3) {
            let document = try #require(owner.model.activeDocument)
            let text = body + "From the formatter \(pass)\r\n"
            try Data(text.utf8).write(to: url, options: .atomic)
            let snapshot = try document.fileStore.readSnapshot(from: url)
            // Deliver the already-read bytes synchronously. Dispatching the
            // monitor may let the first layout win even in a broken build.
            if pass == 1 {
                try #require(editor.scrollOffset != 100_000)
            }
            let result = document.reconcilingExternalSnapshot(snapshot)
            try #require(result.disposition == .reloaded)
            owner.model.tabStore.updateActiveDocument { _ in result.document }
            owner.externalFileController.replaceEditorText(with: result.document.text)
            #expect(editor.text.utf8.elementsEqual(text.utf8))
            if pass == 1, visit == .returnToTop {
                editor.scrollOffset = 0
            }
        }
    }
}

extension SessionViewStateRoundTripTests {
    func reloadInHiddenEditor(
        _ mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, opening: Opening
    ) async throws {
        let controller = mounted.fixture.controller
        let document = try #require(controller.model.activeDocument)
        let url = try #require(document.fileURL)
        if opening == .hiddenMultiSelection {
            try #require(editor.textView.window == nil && editor.isRestoringReadingPosition)
            try #require(editor.selectedRange == NSRange(location: 0, length: 2))
            try #require(editor.selectionSet.primaryRange == (mounted.source as NSString)
                .range(of: "Section 0040"))
        }
        let replacement = mounted.source + "Note\r\n"
        try Data(replacement.utf8).write(to: url, options: .atomic)
        let snapshot = try document.fileStore.readSnapshot(from: url)
        controller.externalFileController.handle(.available(snapshot))
        try await HeadingNativeHarness.wait(in: mounted, stage: "hidden clean reload") {
            editor.textView.string.utf8.elementsEqual(replacement.utf8)
                && controller.model.activeDocument?.state == .clean
        }
        if opening == .hiddenMultiSelection {
            let primary = (mounted.source as NSString).range(of: "Section 0040")
            #expect(editor.selectionSet == EditorSelectionSet(single: primary))
            #expect(editor.committedSelectionForSession == primary)
        }
    }
}
