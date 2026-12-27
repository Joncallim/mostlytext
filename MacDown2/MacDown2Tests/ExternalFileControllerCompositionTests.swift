import AppKit
import EditorCore
@testable import FileCore
import Foundation
@testable import MacDown2
import SwiftUI
import Testing
import Workspace

/// A real probe reads a real file, but only bind and an explicit refresh can cause a read.
/// A second filesystem event cannot accidentally turn a dropped invalidation into a pass.
private struct SilentWatcher: DocumentDirectoryWatching, DocumentDirectoryWatcherHandle {
    func watch(_: URL, onSignal _: @escaping @Sendable (DocumentDirectorySignal) -> Void)
        throws -> any DocumentDirectoryWatcherHandle {
        self
    }

    func cancel() {}
}

extension ExternalSourceFidelityTests.Fixture {
    @MainActor
    func mount() throws -> NSWindow {
        let binding = Binding<String>(
            get: { model.activeDocument?.text ?? "" },
            set: { text in model.tabStore.updateActiveDocument { $0.edited(text: text) } }
        )
        let host = NSHostingView(rootView: EditorView(
            text: binding, identity: editor.identity, configuration: .default, store: editorStore
        ))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 230),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        host.layoutSubtreeIfNeeded()
        try #require(editor.textView.window === window)
        try #require(window.makeFirstResponder(editor.textView))
        return window
    }

    func mark(length: Int = 0) {
        editor.selectedRange = NSRange(location: 5, length: length)
        editor.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0),
                                      replacementRange: NSRange(location: NSNotFound, length: 0))
    }
}

extension ExternalSourceFidelityTests {
    private var draft: String {
        "a😀e\u{301} end\r\n"
    }

    private var silentMonitor: DocumentFileMonitor {
        DocumentFileMonitor(debounce: .zero, watcher: SilentWatcher(),
                            prober: DocumentFileProbe(), sleeper: { _ in })
    }

    private func observeWhileMarked(_ fixture: Fixture, url: URL) async throws {
        let controller = fixture.controller
        let observation = HandledObservation()
        controller.afterObservationContextHandled = { context in
            if context.expectedURL == url.standardizedFileURL, case let .available(snapshot) = context.observation {
                observation.text = snapshot.text
            }
        }
        controller.boundURL = nil
        controller.start()
        await controller.bindTask?.value
        try await waitUntil("first read while marked") { observation.text == "first" }
        #expect(fixture.model.activeDocument?.text.isExactlyEqual(to: draft) == true)
        #expect(fixture.model.activeDocument?.state == .clean)
        #expect(fixture.editor.textView.markedRange() == NSRange(location: 5, length: 1))
        try #require(fixture.editor.textView.hasMarkedText())
    }

    @MainActor private final class HandledObservation {
        var text: String?
    }

    @Test(arguments: [false, true])
    func compositionRechecksCurrentBytesAfterAnExternalChange(commit: Bool) async throws {
        let fixture = try fixture(original: draft, monitor: silentMonitor)
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.close() }
        fixture.mark()
        try Data("first".utf8).write(to: fixture.url, options: .atomic)
        try await observeWhileMarked(fixture, url: fixture.url)
        let newest = "latest é\r\n"
        try Data(newest.utf8).write(to: fixture.url, options: .atomic)
        let view = fixture.editor.textView
        let unset = NSRange(location: NSNotFound, length: 0)
        if commit {
            view.insertText("日", replacementRange: unset)
        } else {
            view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: unset)
        }
        let expected = commit ? "a😀e\u{301}日 end\r\n" : newest
        try await waitUntil("fresh disk revision") {
            commit ? fixture.model.activeDocument?.state == .conflict : fixture.model.activeDocument?.text == newest
        }
        let current = try #require(fixture.model.activeDocument)
        let disk = try current.fileStore.readSnapshot(from: fixture.url)
        #expect(!view.hasMarkedText())
        #expect(view.string.isExactlyEqual(to: expected))
        #expect(current.text.isExactlyEqual(to: expected))
        #expect(current.state == (commit ? .conflict : .clean))
        #expect((commit ? current.pendingExternalRevision : current.lastKnownRevision)?.sha256 == disk.revision.sha256)
        #expect(try Data(contentsOf: fixture.url) == Data(newest.utf8))
        if commit {
            await fixture.controller.drainRecovery()
            let copy = try await current.recoveryBuffer.load(for: current.id, epoch: current.recoveryEpoch)
            #expect(copy?.isExactlyEqual(to: expected) == true)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func pendingReloadAfterAccentBackspace(replacingSelection: Bool, undoEnabled: Bool) async throws {
        let fixture = try fixture(original: draft, monitor: silentMonitor)
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.close() }
        let view = fixture.editor.textView
        view.allowsUndo = undoEnabled
        fixture.editor.selectedRange = NSRange(location: 5, length: replacingSelection ? 1 : 0)
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
        try Data("first".utf8).write(to: fixture.url, options: .atomic)
        try await observeWhileMarked(fixture, url: fixture.url)
        try #require(fixture.controller.compositionRefresh != nil)
        let newest = "a😀e\u{301} latest\r\n"
        try Data(newest.utf8).write(to: fixture.url, options: .atomic)
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: false, keyCode: 51
        ))
        view.keyDown(with: event)
        try #require(!view.hasMarkedText())
        #expect(fixture.model.activeDocument?.state == (replacingSelection ? .dirty : .clean))
        try await waitUntil("resolved disk change") {
            fixture.model.activeDocument?.state == .conflict || fixture.model.activeDocument?.text == newest
        }
        let current = try #require(fixture.model.activeDocument)
        let disk = try current.fileStore.readSnapshot(from: fixture.url)
        let expected = replacingSelection ? "a😀e\u{301}end\r\n" : newest
        #expect(fixture.controller.compositionRefresh == nil)
        #expect(view.string.isExactlyEqual(to: expected))
        #expect(current.text.isExactlyEqual(to: expected))
        #expect(current.state == (replacingSelection ? .conflict : .clean))
        let revision = replacingSelection ? current.pendingExternalRevision : current.lastKnownRevision
        #expect(revision?.sha256 == disk.revision.sha256)
        #expect(try Data(contentsOf: fixture.url) == Data(newest.utf8))
        #expect(fixture.editor.selectedRange == NSRange(location: 5, length: 0))
    }

    @Test func compositionStartingDuringMoveCleanupKeepsTheMoveAndTheMarkedText() async throws {
        let fixture = try fixture(original: draft, monitor: silentMonitor)
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.close() }
        let source = try #require(fixture.model.activeDocument)
        let url = fixture.directory.appendingPathComponent("moved.md")
        try FileManager.default.moveItem(at: fixture.url, to: url)
        try Data("moved bytes".utf8).write(to: url)
        let snapshot = try source.fileStore.readSnapshot(from: url)
        let controller = fixture.controller
        let observation = HandledObservation()
        controller.afterObservationContextHandled = { context in
            if case let .available(latest) = context.observation {
                observation.text = latest.text
            }
        }
        controller.onInitialMoveRecoveryPrepared = { fixture.mark() }
        defer { controller.onInitialMoveRecoveryPrepared = nil }
        await controller.applyMove(snapshot, to: source, model: fixture.model)
        try await waitUntil("destination binding") { observation.text == "moved bytes" }
        #expect(fixture.model.activeDocument?.fileURL == url.standardizedFileURL)
        #expect(fixture.model.activeDocument?.text.isExactlyEqual(to: draft) == true)
        try #require(fixture.editor.textView.hasMarkedText())
        fixture.editor.textView.unmarkText()
        try await waitUntil("conflict at destination") { fixture.model.activeDocument?.state == .conflict }
        let document = try #require(fixture.model.activeDocument)
        #expect(document.fileURL == url.standardizedFileURL)
        #expect(document.text.isExactlyEqual(to: "a😀e\u{301}に end\r\n"))
        #expect(document.recoveryEpoch != source.recoveryEpoch)
        #expect(try Data(contentsOf: url) == Data("moved bytes".utf8))
        #expect(!FileManager.default.fileExists(atPath: fixture.url.path))
    }

    @Test(arguments: [false, true])
    func useDiskCannotReplaceACompositionOrLoseRecovery(startDuringCleanup: Bool) async throws {
        let fixture = try fixture(original: draft)
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.close() }
        let document = try #require(fixture.model.activeDocument)
        try Data("external".utf8).write(to: fixture.url)
        let disk = try document.fileStore.readSnapshot(from: fixture.url)
        let conflict = document.edited(text: draft).reconcilingExternalSnapshot(disk).document
        fixture.model.tabStore.updateActiveDocument { _ in conflict }
        try #require(await conflict.persistRecovery())
        let controller = fixture.controller
        let observation = HandledObservation()
        controller.afterUseExternalRecoveryCleanup = {
            observation.text = "removed"
            if startDuringCleanup {
                fixture.mark()
            }
        }
        defer { controller.afterUseExternalRecoveryCleanup = nil }
        if !startDuringCleanup {
            fixture.mark()
        }
        let result = await controller.applyConflictResolution(.useExternal, snapshot: disk, document: conflict,
                                                              model: fixture.model)
        #expect(result == .superseded)
        #expect((observation.text != nil) == startDuringCleanup)
        #expect(fixture.editor.textView.hasMarkedText())
        #expect(fixture.model.activeDocument?.state == .conflict)
        #expect(fixture.model.activeDocument?.text.isExactlyEqual(to: draft) == true)
        await controller.drainRecovery()
        let copy = try await conflict.recoveryBuffer.load(for: conflict.id, epoch: conflict.recoveryEpoch)
        #expect(copy?.isExactlyEqual(to: draft) == true)
        #expect(try Data(contentsOf: fixture.url) == Data("external".utf8))
    }

    @Test func teardownDuringCompositionCannotAdoptTheDeferredRead() async throws {
        let fixture = try fixture(original: draft, monitor: silentMonitor)
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.close() }
        fixture.mark(length: 1)
        try Data("first".utf8).write(to: fixture.url)
        try await observeWhileMarked(fixture, url: fixture.url)
        fixture.controller.dispose()
        await fixture.controller.bindTask?.value
        fixture.editor.textView.setMarkedText("", selectedRange: NSRange(location: 0, length: 0),
                                              replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(fixture.model.activeDocument?.state == .dirty)
        #expect(fixture.model.activeDocument?.text.isExactlyEqual(to: "a😀e\u{301}end\r\n") == true)
        #expect(fixture.editor.textView.string.isExactlyEqual(to: "a😀e\u{301}end\r\n"))
        #expect(try Data(contentsOf: fixture.url) == Data("first".utf8))
    }
}

extension ExternalSourceFidelityTests {
    private func bindBeforeConflict(_ controller: ExternalFileController) async throws {
        let observation = HandledObservation()
        controller.afterObservationContextHandled = { context in
            if case let .available(snapshot) = context.observation {
                observation.text = snapshot.text
            }
        }
        controller.boundURL = nil
        controller.start()
        await controller.bindTask?.value
        try await waitUntil("original read before conflict") { observation.text == draft }
        controller.afterObservationContextHandled = nil
    }

    @Test(arguments: [false, true])
    func useDiskAfterAMoveBelongsToThePublishedDraft(editDuringSave: Bool) async throws {
        let fixture = try fixture(original: draft, monitor: silentMonitor)
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.close() }
        let controller = fixture.controller
        try await bindBeforeConflict(controller)
        let source = try #require(fixture.model.activeDocument)
        try Data("disk".utf8).write(to: fixture.url)
        let snapshot = try source.fileStore.readSnapshot(from: fixture.url)
        let conflict = source.edited(text: draft).reconcilingExternalSnapshot(snapshot).document
        fixture.model.tabStore.updateActiveDocument { _ in conflict }
        try #require(await conflict.persistRecovery())
        let destination = fixture.directory.appendingPathComponent("moved.md")
        try FileManager.default.moveItem(at: fixture.url, to: destination)
        controller.afterMovePublication = {
            if editDuringSave {
                fixture.mark()
                fixture.editor.textView.insertText("日", replacementRange: NSRange(location: NSNotFound, length: 0))
            }
        }
        defer { controller.afterMovePublication = nil }
        await controller.resolveConflict(.useExternal)
        await controller.drainRecovery()
        let current = try #require(fixture.model.activeDocument)
        #expect(current.fileURL == destination.standardizedFileURL)
        #expect(current.state == (editDuringSave ? .conflict : .clean))
        let expected = editDuringSave ? "a😀e\u{301}日 end\r\n" : "disk"
        #expect(current.text.isExactlyEqual(to: expected))
        #expect(fixture.editor.textView.string.isExactlyEqual(to: expected))
        #expect(try Data(contentsOf: destination) == Data("disk".utf8))
        if editDuringSave {
            let copy = try await current.recoveryBuffer.load(for: current.id, epoch: current.recoveryEpoch)
            #expect(copy?.isExactlyEqual(to: expected) == true)
        }
    }

    @Test func useDiskWhileMarkedDoesNotStartAChoiceToReplayLater() async throws {
        let fixture = try fixture(original: draft, monitor: silentMonitor)
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.close() }
        let controller = fixture.controller
        try await bindBeforeConflict(controller)
        let source = try #require(fixture.model.activeDocument)
        try Data("disk".utf8).write(to: fixture.url)
        let snapshot = try source.fileStore.readSnapshot(from: fixture.url)
        let conflict = source.edited(text: draft).reconcilingExternalSnapshot(snapshot).document
        fixture.model.tabStore.updateActiveDocument { _ in conflict }
        fixture.mark()
        controller.afterConflictSnapshot = { _ in
            fixture.editor.textView.setMarkedText("", selectedRange: NSRange(location: 0, length: 0),
                                                  replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        defer { controller.afterConflictSnapshot = nil }
        await controller.resolveConflict(.useExternal)
        #expect(fixture.editor.textView.hasMarkedText())
        #expect(fixture.model.activeDocument?.state == .conflict)
        #expect(fixture.model.activeDocument?.text.isExactlyEqual(to: draft) == true)
    }

    @Test func reopenWhileMarkedDoesNotPromptOrDiscard() async throws {
        let fixture = try fixture(original: "01234")
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.close() }
        fixture.model.tabStore.updateActiveDocument { $0.edited(text: "01234") }
        fixture.mark()
        let result = await fixture.controller.reopenWithEncoding(.isoLatin1) { _ in
            Issue.record("An existing composition should decline before asking to discard")
            return true
        }
        #expect(result == .superseded)
        #expect(fixture.editor.textView.hasMarkedText())
        #expect(fixture.model.activeDocument?.state == .dirty)
    }
}

extension ExternalSourceFidelityTests {
    @Test func aReturnedSourceCanMoveAgainAfterTheFirstCleanupFailed() async throws {
        let executor = FailFirstMoveMigrationExecutor(failRemoval: true)
        let fixture = try fixture(original: draft, monitor: silentMonitor, executor: executor)
        defer { fixture.close() }
        let model = fixture.model
        let controller = fixture.controller
        let source = try #require(model.activeDocument)
        let first = fixture.directory.appendingPathComponent("first.md")
        let second = fixture.directory.appendingPathComponent("second.md")
        try FileManager.default.moveItem(at: fixture.url, to: first)
        let initial = try source.fileStore.readSnapshot(from: first)
        await controller.applyMove(initial, to: source, model: model)
        try #require(controller.recoveryRetryKind == .remove)
        try FileManager.default.moveItem(at: first, to: fixture.url)
        try Data("returned".utf8).write(to: fixture.url)
        try controller.handle(.available(source.fileStore.readSnapshot(from: fixture.url)))
        try await waitUntil("returned source") { model.activeDocument?.text == "returned" }
        await controller.drainRecovery()
        #expect(controller.pendingMove == nil)
        #expect(controller.recoveryRetryKind == nil)
        let returned = try #require(model.activeDocument)
        try FileManager.default.moveItem(at: fixture.url, to: second)
        let latest = try returned.fileStore.readSnapshot(from: second)
        await controller.applyMove(latest, to: returned, model: model)
        #expect(model.activeDocument?.fileURL == second.standardizedFileURL)
        #expect(model.activeDocument?.text == "returned")
    }
}

extension ExternalSourceFidelityTests {
    @Test(arguments: ["alpha beta gamma delta!", "alpha beta gam", "short"])
    func reloadClampsThePrimarySelectionAndDropsSecondaries(_ updated: String) async throws {
        let fixture = try fixture(original: "alpha beta gamma delta")
        defer { fixture.close() }
        let window = try fixture.mount()
        defer { window.contentView = nil; window.close() }
        let system = fixture.editor
        let top = NSRange(location: 0, length: 5)
        let primary = NSRange(location: 11, length: 5)
        system.selectionSet = EditorSelectionSet(ranges: [top, primary], primaryIndex: 1)
        try #require(system.textView.selectedRanges.count == 2)
        try #require(system.selectedRange == top && system.selectionSet.primaryRange == primary)
        try Data(updated.utf8).write(to: fixture.url, options: .atomic)
        let document = try #require(fixture.model.activeDocument)
        let snapshot = try document.fileStore.readSnapshot(from: fixture.url)
        fixture.controller.handle(.available(snapshot))
        try await waitUntil("external replacement") { system.text.isExactlyEqual(to: updated) }
        let start = min(11, updated.utf16.count)
        let expected = NSRange(location: start, length: min(5, updated.utf16.count - start))
        #expect(system.selectionSet == EditorSelectionSet(single: expected))
        #expect(system.committedSelectionForSession == expected)
        #expect(fixture.model.activeDocument?.state == .clean)
        #expect(try Data(contentsOf: fixture.url) == Data(updated.utf8))
    }
}
