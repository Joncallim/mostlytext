import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    @MainActor
    private final class KeyHistory: NSObject {
        var keys: [NSWindow] = []

        @objc func note(_ notification: Notification) {
            if let window = notification.object as? DocumentWindow {
                keys.append(window)
            }
        }
    }

    @Test("Only the saved document becomes key while reopening a native tab group", arguments: [1, 0, 3])
    func groupingSelectsOnlyTheSavedTab(_ selected: Int) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let records = try groupedDocuments(in: directory)
        let sessions = MemorySessionStore()
        sessions.session = WorkspaceSession(tabs: records, activeTabID: records[selected].id)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
        NSApp.activate()
        let history = KeyHistory()
        NotificationCenter.default.addObserver(
            history, selector: #selector(KeyHistory.note(_:)), name: NSWindow.didBecomeKeyNotification, object: nil
        )
        defer {
            NotificationCenter.default.removeObserver(history)
            for controller in coordinator.controllers.reversed() {
                MathPreviewLiveSourceTests.dispose(.init(coordinator: coordinator, controller: controller,
                                                         tabID: controller.model.tabStore.activeTabID ?? UUID()))
            }
        }

        let start = ContinuousClock.now
        await coordinator.restoreSession(createsUntitledWhenEmpty: false)
        let elapsed = start.duration(to: .now)
        let owners = coordinator.controllers
        let windows = owners.compactMap(\.window)
        try #require(windows.count == records.count)
        let selectedWindow = windows[selected]
        let group = try #require(selectedWindow.tabGroup)
        let keyIndices = history.keys.compactMap { windows.firstIndex(of: $0) }
        print("Session grouped in \(elapsed), expected \(selected), became key \(keyIndices)")
        #expect(!keyIndices.isEmpty && keyIndices.allSatisfy { $0 == selected })
        #expect(NSApp.keyWindow === selectedWindow && group.selectedWindow === selectedWindow)
        #expect(group.windows == windows)
        #expect(owners.map(\.model.tabStore.activeTabID) == records.map(\.id))

        try requireDeferredSiblings(owners, selected: selected, records: records)

        // The user can quit immediately without visiting any other tabs.
        #expect(await coordinator.saveSessionResult().persisted)
        #expect(sessions.session?.activeTabID == records[selected].id)
        #expect(sessions.session?.tabs.map(\.id) == records.map(\.id))
        for (index, record) in records.enumerated() {
            let saved = try #require(sessions.session?.tabs.first { $0.id == record.id })
            #expect(saved.isPinned == record.isPinned)
            #expect(saved.cursorPosition == 4 && saved.selectionLength == 1)
            #expect((saved.scrollOffset ?? 0) > 0)
            let document = try #require(owners[index].model.activeDocument)
            #expect(document.text.utf8.elementsEqual(String(repeating: "Row \(index) 🐈\r\n", count: 180).utf8))
        }
        try await visitRestoredSibling(of: selected, records: records, in: coordinator, sessions: sessions)
        try await finishUnvisitedSibling(of: selected, records: records, in: coordinator)
    }

    func groupedDocuments(in directory: URL) throws -> [TabRecord] {
        try (0 ..< 4).map { index in
            let url = directory.appendingPathComponent("reading-\(index).md")
            let text = String(repeating: "Row \(index) 🐈\r\n", count: 180)
            try Data(text.utf8).write(to: url)
            return TabRecord(id: UUID(), fileURL: url, isPinned: index == 0, cursorPosition: 4, selectionLength: 1,
                             scrollOffset: 640, previewLayout: .editorOnly)
        }
    }

    private func requireDeferredSiblings(
        _ owners: [WindowController], selected: Int, records: [TabRecord]
    ) throws {
        for (index, owner) in owners.enumerated() where index != selected {
            // A hidden document still has an editor, but its presentation
            // must not force layout while AppKit sizes the whole group.
            let identity = records[index].id.uuidString
            let system = try #require(owner.editorStore.existingSystem(for: identity))
            #expect(system.textView.window == nil)
            #expect(system.isDetachedFromEditorView)
            #expect(!system.canApplyCommandEdit)
        }
    }

    func replaceWhileHidden(
        in owner: WindowController, url: URL, editor: EditorTextSystem
    ) async throws {
        let replacement = editor.text + "Written by the formatter\r\n"
        let bytes = Data(replacement.utf8)
        try bytes.write(to: url, options: .atomic)
        let deadline = ContinuousClock.now.advanced(by: .seconds(6))
        while ContinuousClock.now < deadline {
            if let document = owner.model.activeDocument, document.state == .clean,
               document.text.utf8.elementsEqual(replacement.utf8), editor.text.utf8.elementsEqual(replacement.utf8) {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let document = try #require(owner.model.activeDocument)
        #expect(document.state == .clean && document.text.utf8.elementsEqual(replacement.utf8))
        #expect(try Data(contentsOf: url) == bytes)
        #expect(editor.text.utf8.elementsEqual(replacement.utf8))
        #expect(editor.textView.window == nil)
        #expect(editor.selectedRange == NSRange(location: 4, length: 1))
        #expect(editor.scrollOffset > 0)
    }

    private func finishUnvisitedSibling(
        of selected: Int, records: [TabRecord], in coordinator: WindowCoordinator
    ) async throws {
        let index = (selected + 2) % records.count
        let owner = coordinator.controllers[index]
        let window = try #require(owner.window)
        let editor = try #require(owner.editorStore.existingSystem(for: records[index].id.uuidString))
        try #require(editor.textView.window == nil)
        if selected == 0 {
            let key = NSApp.keyWindow
            window.isReleasedWhenClosed = false
            window.close()
            #expect(owner.isClosed)
            #expect(NSApp.keyWindow === key)
            #expect(editor.textView.window == nil)
            #expect(owner.editorStore.existingSystem(for: records[index].id.uuidString) == nil)
        } else if selected == 1 {
            let key = try #require(NSApp.keyWindow)
            let frame = window.frame
            let group = try #require(window.tabGroup)
            group.removeWindow(window)
            #expect(NSApp.keyWindow === key)
            window.orderFront(nil)
            try await settleReadingWindow(window, editor)
            #expect(NSApp.keyWindow === window)
            #expect(editor.textView.window === window && editor.canApplyCommandEdit)
            #expect(editor.selectedRange == NSRange(location: 4, length: 1))
            #expect(editor.scrollOffset > 0)
            #expect(abs(window.frame.width - frame.width) < 2)
        }
    }

    @Test("Displaying a background document does not require keyboard focus")
    func groupingOrdersAnotherWindow() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let records = try groupedDocuments(in: directory)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let sessions = MemorySessionStore()
        sessions.session = WorkspaceSession(tabs: [records[0]], activeTabID: records[0].id)
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
        NSApp.activate()
        defer {
            for controller in coordinator.controllers.reversed() {
                MathPreviewLiveSourceTests.dispose(.init(coordinator: coordinator, controller: controller,
                                                         tabID: controller.model.tabStore.activeTabID ?? UUID()))
            }
        }
        await coordinator.restoreSession(createsUntitledWhenEmpty: false)
        let key = try #require(coordinator.controllers.first?.window)
        try #require(NSApp.keyWindow === key)
        let url = try #require(records[1].fileURL)
        let tab = try WorkspaceTab(
            document: FileDocument(fileURL: url, recoveryBuffer: recovery).load(), cursorPosition: 4,
            selectionLength: 1, scrollOffset: 640, previewLayout: .editorOnly
        )
        let owner = coordinator.makeRestoredController(tab: tab, background: true)
        coordinator.controllers.append(owner)
        coordinator.applyRestoredState(controller: owner, tab: tab)
        let editor = try #require(owner.editorStore.existingSystem(for: tab.id.uuidString))
        try #require(editor.textView.window == nil)
        let window = try #require(owner.window)
        window.tabbingMode = .disallowed
        window.orderFront(nil)
        try await settleReadingWindow(window, editor)
        #expect(NSApp.keyWindow === key)
        #expect(editor.textView.window === window && editor.canApplyCommandEdit)
        #expect(editor.selectedRange == NSRange(location: 4, length: 1))
        #expect(editor.scrollOffset > 0)
    }

    private func visitRestoredSibling(
        of selected: Int, records: [TabRecord], in coordinator: WindowCoordinator, sessions: MemorySessionStore
    ) async throws {
        let index = (selected + 1) % records.count
        let record = records[index]
        let owner = coordinator.controllers[index]
        let window = try #require(owner.window)
        let editor = try #require(owner.editorStore.existingSystem(for: record.id.uuidString))
        let url = try #require(record.fileURL)
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while owner.externalFileController.boundURL == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(owner.externalFileController.boundURL?.standardizedFileURL == url.standardizedFileURL)
        await owner.externalFileController.bindTask?.value
        if selected == 1 {
            try await replaceWhileHidden(in: owner, url: url, editor: editor)
        }
        let host = try #require(NSApp.keyWindow)
        let original = try #require(host.toolbar?.items)
        window.tabGroup?.selectedWindow = window
        try await settleReadingWindow(window, editor)
        #expect(NSApp.keyWindow === window && window.tabGroup?.selectedWindow === window)
        #expect(editor.textView.window === window && editor.canApplyCommandEdit)
        #expect(editor.selectedRange == NSRange(location: 4, length: 1))
        #expect(editor.scrollOffset > 0)
        #expect(try Data(contentsOf: url) == Data(editor.text.utf8))
        #expect(await coordinator.saveSessionResult().persisted)
        #expect(sessions.session?.activeTabID == record.id)
        #expect(sessions.session?.tabs.map(\.isPinned) == records.map(\.isPinned))
        #expect(sessions.session?.tabs.map(\.id) == records.map(\.id))
        let visited = try #require(window.toolbar?.items)
        let actions = original.filter { $0.view != nil }.map(\.label)
        #expect(!actions.isEmpty)
        #expect(visited.filter { $0.view != nil }.map(\.label) == actions)
        if selected == 1 {
            try checkTypingAfterSwitch(window, editor: editor)
        }
    }

    private func checkTypingAfterSwitch(_ window: NSWindow, editor: EditorTextSystem) throws {
        try #require(window.firstResponder === editor.textView)
        let initial = editor.text
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "x", charactersIgnoringModifiers: "x",
            isARepeat: false, keyCode: 7
        ))
        window.sendEvent(event)
        let expected = (initial as NSString).replacingCharacters(in: NSRange(location: 4, length: 1), with: "x")
        #expect(editor.text.utf8.elementsEqual(expected.utf8))
        editor.textView.undoManager?.undo()
        #expect(editor.text.utf8.elementsEqual(initial.utf8))
    }
}
