import AppKit
@testable import MacDown2
import Testing

@Suite("Formatting command state refresh")
@MainActor
struct CommandStateRefreshTests {
    @Test("ordinary typing does not invalidate command state")
    func ordinaryTypingDoesNotRefresh() throws {
        let event = try #require(keyEvent(characters: "a", modifiers: []))
        #expect(!DocumentWindow.shouldRefreshCommandState(for: event))
    }

    @Test("focus transitions and Find opening refresh command state")
    func focusTransitionsRefresh() throws {
        let mouseDown = try #require(mouseEvent(type: .leftMouseDown))
        let appKitEvent = try #require(systemDefinedEvent(type: .appKitDefined))
        #expect(DocumentWindow.shouldRefreshCommandState(for: mouseDown))
        #expect(DocumentWindow.shouldRefreshCommandState(for: appKitEvent))
        let find = try #require(keyEvent(characters: "f", modifiers: .command))
        #expect(DocumentWindow.shouldRefreshCommandState(for: find))
        // Find in Document is ⌃F in this app; opening it from the keyboard moves focus into the field too.
        let findInDocument = try #require(keyEvent(characters: "f", modifiers: .control))
        #expect(DocumentWindow.shouldRefreshCommandState(for: findInDocument))
    }

    private func keyEvent(characters: String, modifiers: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: 0
        )
    }

    private func mouseEvent(type: NSEvent.EventType) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 0
        )
    }

    /// `NSEvent.mouseEvent(with:...)` asserts its `type` is an actual mouse
    /// event; `.appKitDefined` is a system-defined type and must go through
    /// `otherEvent(with:...)` instead (macOS 26's AppKit enforces this
    /// assertion strictly — a prior macOS silently tolerated the mismatch).
    private func systemDefinedEvent(type: NSEvent.EventType) -> NSEvent? {
        NSEvent.otherEvent(
            with: type,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 0,
            data1: 0,
            data2: 0
        )
    }
}

extension DocumentWindowSettingsTests {
    /// A menu key equivalent can reach the command directly, without
    /// an event in DocumentWindow or a query edit in NSTextField.
    @Test(arguments: [false, true])
    func findRefreshesFormattingBeforeTyping(escape: Bool) async throws {
        let domain = "find-commands-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer {
            coordinator.controllers.forEach { $0.close() }
            coordinator.saveTask?.cancel()
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(domain).appendingPathComponent("a.md")
        let bytes = Data("- item".utf8)
        try bytes.write(to: url)
        await coordinator.openDocument(at: url, useAmbientWindow: false)
        let controller = try #require(coordinator.controllers.first)
        let window = try #require(controller.window)
        let id = try #require(controller.model.tabStore.activeTabID)
        let editor = try #require(controller.editorStore.existingSystem(for: id.uuidString))
        window.contentView?.layoutSubtreeIfNeeded()
        try #require(window.makeFirstResponder(editor.textView))
        try #require(coordinator.canPerformMarkdownEditingCommand)
        let beforeFind = coordinator.commandStateRevision
        coordinator.toggleFind()
        let fieldEditor = try #require(window.firstResponder as? NSTextView)
        try #require(fieldEditor.isFieldEditor && fieldEditor !== editor.textView)
        #expect(!coordinator.canPerformMarkdownEditingCommand)
        #expect(coordinator.commandStateRevision != beforeFind)
        #expect(!coordinator.performMarkdownEditingCommand(.bold))

        let beforeClose = coordinator.commandStateRevision
        if escape {
            fieldEditor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        } else {
            coordinator.toggleFind()
        }
        #expect(window.firstResponder === editor.textView)
        #expect(coordinator.canPerformMarkdownEditingCommand)
        #expect(coordinator.commandStateRevision != beforeClose)
        #expect(Data(editor.text.utf8) == bytes)
        #expect(try Data(contentsOf: url) == bytes)
    }
}
