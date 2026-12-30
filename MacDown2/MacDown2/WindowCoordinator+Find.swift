import AppKit
import EditorCore

/// Current-document Find bar toggle (EPIC-22 §6.14, Slice 5a). Split out of
/// `WindowCoordinator.swift`'s main class body, matching
/// `WindowCoordinator+GoToLine.swift`'s same reason (SwiftLint's
/// `type_body_length` budget).
///
/// Unlike Go to Line/Command Palette, Find is an inline bar owned by
/// `DocumentEditorSplitView`'s own per-identity `EditorFindModelStore`
/// (§6.14's explicit departure from this codebase's two existing
/// floating-panel precedents) — there is no panel for this coordinator to
/// create or track. Toggling is just flipping that model's own `isActive`.
extension WindowCoordinator {
    private struct FindTarget {
        let owner: WindowController
        let id: String
        let editor: EditorTextSystem
    }

    private var findTarget: FindTarget? {
        guard let owner = keyEditorController, let tab = owner.model.tabStore.activeTab,
              let editor = owner.editorStore.existingSystem(for: tab.id.uuidString) else { return nil }
        return FindTarget(owner: owner, id: tab.id.uuidString, editor: editor)
    }

    var canUseSelectionForFind: Bool {
        guard let editor = findTarget?.editor else { return false }
        return editor.textView.window?.firstResponder === editor.textView
    }

    func useSelectionForFind() {
        guard let target = findTarget else { return }
        useSelectionForFind(
            target.owner.findStore.model(for: target.id), in: target.editor, pasteboard: NSPasteboard(name: .find)
        )
    }

    /// Only the explicit Use Selection command shares text with the system
    /// Find pasteboard. Opening the bar neither reads nor writes that board.
    func useSelectionForFind(_ model: EditorFindModel, in system: EditorTextSystem, pasteboard: NSPasteboard) {
        guard let window = system.textView.window, window.isKeyWindow, window.attachedSheet == nil,
              window.firstResponder === system.textView, system.canApplyCommandEdit,
              let query = selectedPhrase(in: system) else { return }
        model.useSelectionForFind(query.text, range: query.range)
        pasteboard.clearContents()
        pasteboard.setString(query.text, forType: .string)
    }

    private func selectedPhrase(in system: EditorTextSystem) -> (text: String, range: NSRange)? {
        let selection = system.selectionSet.primaryRange
        guard selection.length > 0, let storage = system.textView.textStorage,
              selection.location >= 0, selection.location <= storage.length,
              selection.length <= storage.length - selection.location else { return nil }
        return ((storage.string as NSString).substring(with: selection), selection)
    }

    /// Shows the Find bar for the key window's active tab, or hides it if
    /// already showing. A no-op with no live editor in the key window's
    /// active tab, mirroring `toggleGoToLine()`'s same guard.
    func toggleFind() {
        guard let target = findTarget else { return }
        toggleFind(target.owner.findStore.model(for: target.id), in: target.editor)
    }

    func toggleFind(_ model: EditorFindModel, in system: EditorTextSystem) {
        let origin = system.textView.window
        if model.isActive {
            // Removing the bar cannot end composition in another field.
            guard origin?.firstResponder === system.textView || !FindQueryInput.isComposing(in: origin) else { return }
            FindQueryInput.returnFocus(for: model, to: system)
            model.isActive = false
        } else {
            guard let window = origin, window.isKeyWindow, window.attachedSheet == nil,
                  system.canApplyCommandEdit, !FindQueryInput.isComposing(in: window) else { return }
            if let selection = selectedPhrase(in: system) {
                model.query = selection.text
            }
            model.pendingRevealNavigationToken = folderSearchNavigationDidChange()
            model.isActive = true
            // Commit the dock before AppKit can deliver the next keystroke.
            window.contentView?.layoutSubtreeIfNeeded()
            guard model.isActive, system.textView.window === window, system.canApplyCommandEdit,
                  !FindQueryInput.isComposing(in: window) else { return }
            if !FindQueryInput.takeFocus(for: model, in: window), window.firstResponder === system.textView {
                FindQueryInput.moveFocus(to: nil, in: window)
            }
            return
        }
        // Closing: clear highlighting immediately rather than waiting for
        // `FindBarView.onClose` to run — that closure only fires while the
        // bar's own view is still on screen to call it; toggling `isActive`
        // straight from the menu command removes the view on the very same
        // update, so nothing would otherwise call `setFindHighlights` to
        // clear the now-stale highlight ranges from the last search.
        system.setFindHighlights(matches: [], currentIndex: nil)
    }
}
