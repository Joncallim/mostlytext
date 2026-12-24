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
    /// Shows the Find bar for the key window's active tab, or hides it if
    /// already showing. A no-op with no live editor in the key window's
    /// active tab, mirroring `toggleGoToLine()`'s same guard.
    func toggleFind() {
        guard let originWindow = NSApp.keyWindow,
              let originController = controllers.first(where: { $0.window == originWindow }),
              let activeTab = originController.model.tabStore.activeTab,
              let system = originController.editorStore.existingSystem(for: activeTab.id.uuidString)
        else { return }

        let identity = activeTab.id.uuidString
        let model = originController.findStore.model(for: identity)
        toggleFind(model, in: system)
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
            let selection = system.selectionSet.primaryRange
            if selection.length > 0, let storage = system.textView.textStorage,
               selection.location >= 0, selection.location <= storage.length,
               selection.length <= storage.length - selection.location {
                model.query = (storage.string as NSString).substring(with: selection)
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
