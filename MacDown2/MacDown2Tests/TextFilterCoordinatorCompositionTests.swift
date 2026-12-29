import AppKit
import AppSettings
import EditorCore
import FileCore
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import Testing
import TextFilters
import Themes
import Workspace

/// Composition (IME) fail-open coverage for `TextFilterCoordinator`, split from `TextFilterCoordinatorTests` for size.
@MainActor
extension TextFilterCoordinatorTests {
    @Test(arguments: ["marked", "retired", "edited", "selection", "detached"])
    func invalidSourceDoesNotLaunchACommand(_ change: String) async throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let started = directory.appendingPathComponent("started")
        let command = try Self.makeCommand(
            """
            #!/bin/sh
            cat > "\(started.path)"
            printf 'changed'
            """,
            in: directory
        )
        let fixture = try Self.makeController()
        let controller = fixture.controller
        defer { controller.close() }
        let filters = fixture.coordinator.textFilterCoordinator
        let target = try #require(filters.editingTarget(for: controller))
        let system = target.textSystem
        switch change {
        case "marked":
            system.textView.setMarkedText(
                "ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: 0, length: 0)
            )
            try #require(system.textView.hasMarkedText())
            #expect(filters.editingTarget(for: controller) == nil)
        case "retired":
            fixture.coordinator.controllers = []
            #expect(filters.editingTarget(for: controller) == nil)
        case "edited":
            system.textView.insertText("z", replacementRange: NSRange(location: 0, length: 0))
        case "selection":
            system.textView.setSelectedRange(NSRange(location: 4, length: 3))
        default:
            system.setAwaitingEditorView(true)
        }
        let source = system.text
        await filters.run(command, against: target)
        #expect(!FileManager.default.fileExists(atPath: started.path))
        #expect(system.text == source)
        #expect(controller.textFilterTaskHandles.isEmpty)
        if change == "marked" {
            #expect(system.textView.hasMarkedText())
        }
    }

    @Test func menuFilterTargetsOnlyTheWindowChosenBeforeDispatch() async throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try Self.makeController()
        let coordinator = fixture.coordinator
        defer { coordinator.controllers.forEach { $0.close() } }
        let other = directory.appendingPathComponent("other.md")
        try Data("other".utf8).write(to: other)
        await coordinator.openDocument(at: other, useAmbientWindow: false)
        let second = try #require(coordinator.controllerForDocument(url: other))
        let firstSystem = try #require(fixture.controller.editorStore.existingSystem(for: fixture.tabID.uuidString))
        let otherID = try #require(second.model.tabStore.activeTabID)
        let otherSystem = try #require(second.editorStore.existingSystem(for: otherID.uuidString))
        firstSystem.selectedRange = NSRange(location: 4, length: 3)
        let command = try Self.makeCommand("#!/bin/sh\ntr 'a-z' 'A-Z'\n", in: directory)
        let filters = coordinator.textFilterCoordinator
        #expect(filters.runFromMenu(command, in: nil) == nil)
        let pending = try #require(filters.runFromMenu(command, in: fixture.controller.window))
        second.window?.makeKeyAndOrderFront(nil)
        await pending.value
        #expect(firstSystem.text == "one TWO")
        #expect(otherSystem.text == "other")
        firstSystem.undoManager.undo()
        #expect(firstSystem.text == "one two")
    }

    /// Cross-feature review (2026-10-11), F1: a composition started while the filter ran is invisible to the
    /// content-revision baseline (marked text posts no `didChange`), so the result was applied at stale offsets.
    @Test func aCompositionStartedWhileTheFilterRunsDiscardsTheResultAndKeepsTheComposition() async throws {
        let directory = try Self.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let gate = directory.appendingPathComponent("gate")
        let fixture = try Self.makeController(text: "one two")
        let textSystem = try #require(fixture.controller.editorStore.existingSystem(for: fixture.tabID.uuidString))
        textSystem.textView.setSelectedRange(NSRange(location: 4, length: 3)) // "two"
        let command = try Self.makeGatedCommand(gate: gate, in: directory)
        let target = try Self.target(controller: fixture.controller, tabID: fixture.tabID)

        let runTask = Task {
            await fixture.coordinator.textFilterCoordinator.run(command, against: target)
        }
        try await Task.sleep(for: .milliseconds(100))

        textSystem.textView.setMarkedText(
            "\u{306B}\u{307B}\u{3093}",
            selectedRange: NSRange(location: 3, length: 0),
            replacementRange: NSRange(location: 0, length: 0)
        )
        #expect(textSystem.textView.hasMarkedText())
        let textDuringComposition = textSystem.text

        try "go".write(to: gate, atomically: true, encoding: .utf8)
        await runTask.value

        #expect(!textSystem.textView.string.contains("TWO"), "the uppercased filter output must not have been applied")
        #expect(textSystem.text == textDuringComposition, "the filter result must not splice into the composition")
        #expect(textSystem.textView.hasMarkedText(), "the composition must still be active")
    }
}

extension SessionViewStateRoundTripTests {
    @Test func filterHistoryRetiresOnlyTheMatchingDraftAndCanRecoverTheNextEdit() async throws {
        let directory = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("filter.txt")
        let original = "one two\r\n"
        try Data(original.utf8).write(to: url)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let coordinator = makeCoordinator(sessions: MemorySessionStore(), recovery: recovery)
        let tab = try WorkspaceTab(
            document: FileDocument(fileURL: url, recoveryBuffer: recovery).load(),
            cursorPosition: 0, selectionLength: 0, previewLayout: .editorOnly
        )
        let mounted = try present(tab, in: coordinator)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let owner = mounted.fixture.controller
        let editor = try #require(owner.editorStore.existingSystem(for: tab.id.uuidString))
        try #require(mounted.window.makeFirstResponder(editor.textView))
        try await settleInitialMonitoring(of: coordinator)
        let command = try TextFilterCoordinatorTests.makeCommand("#!/bin/sh\ntr 'a-z' 'A-Z'\n", in: directory)
        let target = try TextFilterCoordinatorTests.target(controller: owner, tabID: tab.id)
        await coordinator.textFilterCoordinator.run(command, against: target)
        let filtered = try #require(owner.model.activeDocument)
        try #require(filtered.state == .dirty && filtered.text == "ONE TWO\r\n")
        try #require(await filtered.persistRecovery())
        owner.externalFileController.applyHistory(original, from: ObjectIdentifier(mounted.window))
        try #require(owner.model.activeDocument?.text == filtered.text)
        editor.undoManager.undo()
        #expect(editor.text == original)
        #expect(owner.model.activeDocument?.state == .clean)
        await owner.externalFileController.drainRecovery()
        #expect(try await recovery.load(for: filtered.id, epoch: filtered.recoveryEpoch) == nil)
        editor.undoManager.redo()
        let next = try #require(owner.model.activeDocument)
        #expect(next.state == .dirty)
        #expect(next.text == filtered.text)
        #expect(await next.persistRecovery())
        #expect(try await recovery.load(for: filtered.id, epoch: filtered.recoveryEpoch) == filtered.text)
        #expect(try Data(contentsOf: url) == Data(original.utf8))
    }
}
