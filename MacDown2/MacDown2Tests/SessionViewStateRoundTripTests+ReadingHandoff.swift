import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    func verifyRestyledViewport(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, minimum: Int
    ) async throws {
        // Repeat the highlighter's attribute-only repaint after the first alignment.
        let position = editor.scrollOffset
        let storage = try #require(editor.textView.textStorage)
        storage.beginEditing()
        storage.edited(.editedAttributes, range: NSRange(location: 0, length: storage.length), changeInLength: 0)
        storage.endEditing()
        editor.textView.needsLayout = true
        editor.textView.layoutSubtreeIfNeeded()
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: minimum)
        #expect(editor.scrollOffset == position)
    }

    @Test("The rendered split follows the source anchor without visiting the estimated pixel")
    func readingInMountedSplit() async throws {
        try await withReadingWindow { mounted, editor, tab, sessions in
            let coordinator = mounted.fixture.coordinator
            let controller = mounted.fixture.controller
            let offset = 80 * "## Section 0000\r\n\r\n".utf16.count
            let digest = await WindowCoordinator.readingDigests([tab.id: tab.document.text])
            let selection = editor.selectedRange
            sessions.workspaceState.editorReadingPositions[tab.id] = try EditorReadingPosition(
                recoveryEpoch: tab.document.recoveryEpoch, sourceSHA256: #require(digest[tab.id]),
                selection: selection, scrollOffset: 1500, topUTF16: offset, fragmentOffset: 2
            )
            await coordinator.prepareEditorPositions(for: [tab])
            editor.scrollOffset = 0
            coordinator.applyReadingPosition(tab, to: editor, in: controller)
            try #require(editor.isRestoringReadingPosition)
            #expect(editor.scrollOffset != 1500)
            try await HeadingNativeHarness.wait(in: mounted, stage: "session source settled") {
                !editor.isRestoringReadingPosition
            }
            #expect(editor.topVisibleUTF16Offset == offset)
            try await self.requireAlignedViewport(in: mounted, editor: editor, minimum: 79, previewSection: 80)
            #expect(editor.topVisibleUTF16Offset == offset)
            #expect(editor.selectedRange == selection)
            #expect(editor.text.utf8.elementsEqual(tab.document.text.utf8))
        }
    }

    @Test("Marked input arriving during publication cannot replace a committed cursor", arguments: [false, true])
    func readingDuringComposition(movedDuringSave: Bool) async throws {
        try await withReadingWindow { mounted, editor, tab, sessions in
            let coordinator = mounted.fixture.coordinator
            let view = editor.textView
            try #require(mounted.window.makeFirstResponder(view))
            let controller = mounted.fixture.controller
            if movedDuringSave {
                let draft = tab.document.text + "draft"
                editor.setText(draft)
                controller.model.tabStore.updateActiveDocument { $0.edited(text: draft) }
                controller.updateTitleAndEditedState()
                await coordinator.awaitScheduledSessionSaveForTesting()
            }
            let document = try #require(controller.model.activeDocument)
            let end = document.text.utf16.count
            let caret = NSRange(location: end, length: 0)
            editor.selectedRange = movedDuringSave ? NSRange(location: 3, length: 2) : caret
            coordinator.afterSessionRecoveryPersisted = {
                coordinator.afterSessionRecoveryPersisted = nil
                if movedDuringSave {
                    editor.selectedRange = caret
                }
                view.setMarkedText("拼音", selectedRange: NSRange(location: 2, length: 0),
                                   replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            defer { view.unmarkText() }
            let result = await coordinator.saveSessionResult()
            try #require(view.hasMarkedText() && editor.selectedRange.location == end + 2)
            try #require(result.persisted)
            let record = try #require(sessions.session?.tabs.first)
            try #require(editor.committedSelectionForSession == caret)
            #expect(record.cursorPosition == end)
            #expect(record.selectionLength == 0)
            if movedDuringSave {
                try #require(document.state == .dirty)
                #expect(record.documentRecoveryEpoch == document.recoveryEpoch)
                let saved = try await document.recoveryBuffer.load(for: document.id, epoch: document.recoveryEpoch)
                #expect(saved?.utf8.elementsEqual(document.text.utf8) == true)
            }
            #expect(sessions.workspaceState.editorReadingPositions[tab.id] == nil)

            // A second publication can begin while the same IME still owns
            // provisional text. The canonical record still names the old text.
            try #require(view.hasMarkedText())
            try #require(await coordinator.saveSessionResult().persisted)
            #expect(sessions.session?.tabs.first?.cursorPosition == end)
            #expect(sessions.session?.tabs.first?.selectionLength == 0)
            #expect(sessions.workspaceState.editorReadingPositions[tab.id] == nil)
        }
    }

    @Test("A failed write keeps the saved hint and a changed file rejects it")
    func readingAfterFailedSave() async throws {
        try await withReadingWindow { mounted, editor, tab, sessions in
            let coordinator = mounted.fixture.coordinator
            let original = tab.document.text
            #expect(await coordinator.saveSessionResult().persisted)
            let saved = try #require(sessions.workspaceState.editorReadingPositions[tab.id])
            editor.scrollOffset = 500
            sessions.refusesSaves = true
            #expect(await !coordinator.saveSessionResult().persisted)
            #expect(sessions.workspaceState.editorReadingPositions[tab.id] == saved)
            var stale = tab
            stale.scrollOffset = saved.scrollOffset
            stale.cursorPosition = saved.selection.location
            stale.selectionLength = saved.selection.length
            await coordinator.prepareEditorPositions(for: [stale])
            try #require(coordinator.restoredEditorPositions[tab.id] == saved)
            stale.document = FileDocument(
                fileURL: tab.document.fileURL, text: original.replacingOccurrences(of: "0001", with: "0002"),
                recoveryBuffer: tab.document.recoveryBuffer,
                documentID: tab.document.id, recoveryEpoch: tab.document.recoveryEpoch
            )
            await coordinator.prepareEditorPositions(for: [stale])
            #expect(coordinator.restoredEditorPositions.isEmpty)
        }
    }

    @Test("An Outline click in Preview Only keeps the same section in Split", arguments: [false, true])
    func readingAfterHiddenOutlineJump(earlierPosition: Bool) async throws {
        try await withReadingWindow { mounted, editor, tab, _ in
            let owner = mounted.fixture.controller
            let outline = owner.outlineController
            let width = "## Section 0000\r\n\r\n".utf16.count
            let target = 80 * width
            owner.model.tabStore.setPreviewLayout(.previewOnly, for: tab.id)
            try await HeadingNativeHarness.wait(in: mounted, stage: "detached preview and outline") {
                editor.isDetachedFromEditorView && editor.textView.window == nil && outline.items.count == 120
                    && owner.markdownPreviewNavigation.displayedFrame != nil
            }
            if earlierPosition {
                let scroll = try #require(owner.markdownPreviewNavigation.mounted?.scroll)
                scroll.queueHeadingJump(toLine: 41, animated: false) { true }
                try await self.requireAlignedViewport(in: mounted, editor: editor, minimum: 18, previewSection: 20)
                try #require(editor.requestedOrVisiblePosition().topVisibleUTF16Offset == 20 * width)
            }

            outline.activate(80)
            try #require(outline.pendingJumpLineRange?.lowerBound == 161)
            try await HeadingNativeHarness.wait(in: mounted, stage: "Outline request consumed") {
                outline.pendingJumpLineRange == nil
            }
            let heading = editor.selectedRange
            #expect(heading.location == target && heading.length >= "## Section 0080".utf16.count)
            #expect(editor.isRestoringReadingPosition)
            #expect(editor.requestedOrVisiblePosition().topVisibleUTF16Offset == target)
            try await self.requireAlignedViewport(in: mounted, editor: editor, minimum: 77, previewSection: 80)
            owner.model.tabStore.setPreviewLayout(.defaultMode, for: tab.id)
            try await HeadingNativeHarness.wait(in: mounted, stage: "new reader position settled") {
                editor.textView.window === owner.window && !editor.isRestoringReadingPosition
            }
            try await self.requireAlignedViewport(in: mounted, editor: editor, minimum: 77, previewSection: 80)
            #expect(editor.topVisibleUTF16Offset == target)
            #expect(editor.selectedRange == heading)
            #expect(editor.text.isExactlyEqual(to: tab.document.text))
        }
    }

    private func withReadingWindow(
        _ check: @MainActor (HeadingNativeHarness.Mounted, EditorTextSystem, WorkspaceTab,
                             MemorySessionStore) async throws -> Void
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("sections.md")
        let source = (0 ..< 120).map { String(format: "## Section %04d\r\n\r\n", $0) }.joined()
        try Data(source.utf8).write(to: url)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let sessions = MemorySessionStore()
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
        let tab = try WorkspaceTab(
            document: FileDocument(fileURL: url, recoveryBuffer: recovery).load(),
            cursorPosition: 0, selectionLength: 0, scrollOffset: 1500, previewLayout: .split(fraction: 0.5)
        )
        let mounted = try present(tab, in: coordinator)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let editor = try #require(mounted.fixture.controller.editorStore.existingSystem(for: tab.id.uuidString))
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: 12)
        try await check(mounted, editor, tab, sessions)
    }
}
