import AppKit
import EditorCore
import Foundation
import TextFilters
import Workspace

/// Orchestrates running one discovered text-filter command against a
/// document's active editor (epic-14-implementation.md §7.2, §17 Slice 6).
///
/// A value type with no stored state of its own, mirroring
/// `ExportCoordinator`'s shape: the window coordinator hands one out per
/// menu/palette evaluation, and nothing must survive between them. The
/// running command's own lifetime is owned by the originating
/// `WindowController` (`registerTextFilterTask`/`clearTextFilterTask`), not
/// by this struct or by an unstructured `Task` the caller forgets to keep a
/// handle to (post-review finding #5).
@MainActor
struct TextFilterCoordinator {
    private let coordinator: WindowCoordinator
    /// Presents one failure alert. A real `NSAlert` sheet by default;
    /// overridable so tests can deterministically assert *whether* a
    /// failure would have been presented (and to whom) without driving
    /// real UI (post-review finding #7's own suggestion — "introduce a
    /// small alert-presenter/test seam rather than making the UI behavior
    /// untestable").
    private let alertPresenter: (Error, String, NSWindow) async -> Void

    init(
        coordinator: WindowCoordinator,
        alertPresenter: @escaping (Error, String, NSWindow) async -> Void = TextFilterCoordinator.presentAlert
    ) {
        self.coordinator = coordinator
        self.alertPresenter = alertPresenter
    }

    /// `true` when the key window has an active document with a live
    /// editor text system. Text filters operate on plain selected/whole
    /// text (§5) — no format restriction, unlike the Markdown- and
    /// JSON-specific formatting commands.
    var canRunTextFilters: Bool {
        _ = coordinator.commandStateRevision
        return editingTarget(in: NSApp.keyWindow) != nil
    }

    /// Capture the document and selection in the menu action itself. The user
    /// can move focus again before a newly scheduled task gets to run.
    @discardableResult
    func runFromMenu(_ command: TextFilterCommand, in window: NSWindow?) -> Task<Void, Never>? {
        guard let target = editingTarget(in: window) else { return nil }
        return Task { await run(command, against: target) }
    }

    /// Runs `command` against an explicit `target` rather than resolving
    /// one from `NSApp.keyWindow`.
    ///
    /// This is the seam the command palette uses: the palette itself
    /// becomes the key window while it is open, so a filter it invokes
    /// must target the document window the palette was opened *from*,
    /// captured before presentation — not whatever window happens to be
    /// key by the time this async command completes (post-review
    /// finding #7). It also lets tests drive the full mutation/undo/
    /// staleness path against a real `EditorTextSystem` without depending
    /// on real window-server key-window state (finding #12).
    ///
    /// Applies the output as exactly one undoable edit on success; shows
    /// an alert naming the command on failure, except cancellation, which
    /// is a deliberate withdrawal, not an error (§9). A completion that
    /// arrives after the originating document changed (a live edit,
    /// external reload, tab close, ...) is discarded without mutating
    /// anything — mirroring `WindowCoordinator.performJSONFormatting`'s
    /// same stale-completion policy (post-review finding #1).
    func run(_ command: TextFilterCommand, against target: TextFilterEditingTarget) async {
        // Every other explicit-target palette command (New Tab, Save,
        // Close Tab, ...) visibly returns focus to its target window as a
        // natural side effect of the AppKit operation it performs. A text
        // filter has no such side effect of its own — it only ever
        // mutates a text view — so without this, invoking one from the
        // palette while a *different* window (B) is ambient silently
        // mutates A off-screen: the user is left looking at B with no
        // indication anything happened at all (manual verification
        // finding). Brought forward immediately, not after the filter
        // completes, so this matches every other command's synchronous
        // feel rather than leaving the window dark for however long the
        // filter takes to run.
        guard isCurrent(target, checkingSelection: true) else { return }
        target.window.makeKeyAndOrderFront(nil)
        guard isCurrent(target, checkingSelection: true) else { return }

        let selection = target.selection
        let liveText = target.textSystem.textView.string as NSString
        guard selection.location >= 0, selection.length >= 0, selection.location <= liveText.length,
              selection.length <= liveText.length - selection.location else { return }
        let input = selection.length == 0 ? (liveText as String) : liveText.substring(with: selection)
        let controller = target.controller
        let documentURL = target.documentURL

        let task = Task { @MainActor in
            guard isCurrent(target, checkingSelection: true) else { return }
            do {
                let output = try await TextFilterRunner().run(command, input: input, documentURL: documentURL)
                applyIfStillCurrent(output, to: target, commandName: command.name)
            } catch TextFilterError.cancelled {
                // The user withdrew the action (e.g. closed the window mid-run);
                // there is nothing to report (§9).
            } catch {
                // A genuine failure (launch/nonzero-exit/timeout/...) can
                // race a supersession or window close: the task backing
                // this run may already be cancelled, or its originating
                // window may already be gone, by the time the error
                // reaches here. Either way withdrawal wins — surfacing an
                // alert for a run the user (or a newer run) already
                // withdrew would contradict the same "cancellation is
                // silent" policy this catches TextFilterError.cancelled
                // for, and falling back to a global `runModal()` alert
                // when the origin is gone would turn a window-owned
                // operation into an app-wide interruption
                // (second-adversarial-pass finding #7).
                guard isCurrent(target, checkingSelection: false), let window = controller.window else { return }
                await alertPresenter(error, command.name, window)
            }
        }
        let token = controller.registerTextFilterTask(task, forTab: target.tabID)
        await task.value
        controller.clearTextFilterTask(forTab: target.tabID, token: token)
    }

    // MARK: - Applying a successful result

    /// The input selection is frozen at invocation. Once sent, keep the
    /// original replacement range even if the user moves the caret.
    private func applyIfStillCurrent(_ output: String, to target: TextFilterEditingTarget, commandName: String) {
        guard isCurrent(target, checkingSelection: false) else { return }
        let range = target.selection.length > 0
            ? target.selection
            : NSRange(location: 0, length: target.textSystem.textView.string.utf16.count)
        target.textSystem.applyExternalReplacement(output, in: range, undoActionName: commandName)
    }

    private func isCurrent(_ target: TextFilterEditingTarget, checkingSelection: Bool) -> Bool {
        guard !Task.isCancelled, let live = editingTarget(for: target.controller) else { return false }
        return live.window === target.window && live.tabID == target.tabID && live.textSystem === target.textSystem
            && live.documentGeneration == target.documentGeneration && live.epoch == target.epoch
            && live.documentURL == target.documentURL && live.editorRevision == target.editorRevision
            && (!checkingSelection || live.selection == target.selection)
    }

    // MARK: - Failure presentation

    private static func presentAlert(_ error: Error, commandName: String, on window: NSWindow) async {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "\"\(commandName)\" Failed")
        alert.informativeText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            alert.beginSheetModal(for: window) { _ in continuation.resume() }
        }
    }

    // MARK: - Target resolution

    /// Everything a filter run needs to know about the document it targets,
    /// captured once at invocation time. Not `private` — the command
    /// palette builds one via `editingTarget(for:)` from an explicit
    /// origin controller, and app-target tests build one directly against
    /// a real `WindowController`/`EditorTextSystem` (finding #12).
    struct TextFilterEditingTarget {
        let controller: WindowController
        let window: NSWindow
        let tabID: UUID
        let textSystem: EditorTextSystem
        let documentURL: URL?
        let documentGeneration: UInt
        let epoch: UUID
        let editorRevision: UInt64
        let selection: NSRange
    }

    private func editingTarget(in window: NSWindow?) -> TextFilterEditingTarget? {
        guard let window, let controller = coordinator.controllers.first(where: { $0.window === window })
        else { return nil }
        return editingTarget(for: controller)
    }

    func editingTarget(for controller: WindowController) -> TextFilterEditingTarget? {
        guard !controller.isClosed, controller.coordinator === coordinator,
              coordinator.controllers.contains(where: { $0 === controller }),
              let window = controller.window, let activeTab = controller.model.tabStore.activeTab,
              let textSystem = controller.editorStore.existingSystem(for: activeTab.id.uuidString),
              // The filter protocol accepts one input and replacement range.
              // AppKit can report just the primary caret for a column selection.
              textSystem.canApplyCommandEdit, !textSystem.selectionSet.isMultiple
        else { return nil }
        return TextFilterEditingTarget(
            controller: controller,
            window: window,
            tabID: activeTab.id,
            textSystem: textSystem,
            documentURL: activeTab.document.fileURL,
            documentGeneration: activeTab.document.mutationGeneration,
            epoch: activeTab.document.recoveryEpoch,
            editorRevision: textSystem.contentRevision,
            selection: textSystem.textView.selectedRange()
        )
    }
}
