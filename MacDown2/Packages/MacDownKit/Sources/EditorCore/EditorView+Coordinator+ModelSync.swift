import AppKit
import SwiftUI

/// The last text both sides agreed on, so a model replacement that has not been pushed into the view yet (a render
/// is pending, or an IME composition is open and `updateNSView` skips the push) is never reverted when the view
/// publishes its own, now stale, text.
struct EditorModelSyncState {
    var lastSyncedText: String?
    var isUpdatingView = false
    var pendingSelection: Task<Void, Never>?
}

extension EditorView.Coordinator {
    /// AppKit can reset the selection synchronously inside updateNSView.
    /// The status bar and outline write SwiftUI state, so let the view
    /// update finish first. A later user selection still reports immediately.
    @MainActor func publishSelection(in owner: EditorTextSystem) {
        if let pending = sync.pendingSelection {
            pending.cancel()
            sync.pendingSelection = nil
        }
        guard sync.isUpdatingView else {
            onSelectionChange?(owner.selectionSet.primaryRange)
            return
        }
        guard onSelectionChange != nil else { return }
        sync.pendingSelection = Task { @MainActor [weak self, weak owner] in
            guard !Task.isCancelled, let self else { return }
            sync.pendingSelection = nil
            guard let owner, system === owner, owner.textView.delegate === self,
                  !owner.isDetachedFromEditorView else { return }
            onSelectionChange?(owner.selectionSet.primaryRange)
        }
    }

    @MainActor func noteSynced(_ text: String) {
        sync.lastSyncedText = text
        system?.lastExternalReplacementText = nil
    }

    /// Called before the view publishes its text (a text change, an undo/redo). When the model changed since the last
    /// agreed text, and it is not simply the text an external replacement just wrote into the view, the view's text
    /// (the old text plus whatever was typed or composed since) is stale: adopt the model instead of publishing.
    /// Returns `true` when the model was adopted and the view's text must not be published.
    @MainActor func adoptReplacedModelIfNeeded(into system: EditorTextSystem) -> Bool {
        guard let model = textBinding?.wrappedValue, let synced = sync.lastSyncedText,
              !model.isExactlyEqual(to: synced),
              !(system.lastExternalReplacementText.map { model.isExactlyEqual(to: $0) } ?? false),
              !model.isExactlyEqual(to: system.text) else { return false }
        isApplyingModelText = true
        system.setText(model)
        isApplyingModelText = false
        sync.lastSyncedText = model
        system.textView.sizeToFit()
        // The replacement bypasses the normal history notification and
        // may change the number of digits before SwiftUI renders again.
        gutterView?.updateThickness()
        return true
    }
}
