import AppKit

/// One history per document. A new binding value may arrive before the
/// next SwiftUI render. AppKit must never replay the previous text in it.
@MainActor
final class EditorUndoManager: UndoManager {
    weak var system: EditorTextSystem?
    private var resetAfterReplay = false

    override func undo() {
        guard !adoptPendingReplacement() else { return }
        super.undo()
        finishReplay()
    }

    override func redo() {
        guard !adoptPendingReplacement() else { return }
        super.redo()
        finishReplay()
    }

    private func adoptPendingReplacement() -> Bool {
        guard let system, let coordinator = system.textView.delegate as? EditorView.Coordinator,
              coordinator.system === system else { return false }
        return coordinator.adoptReplacedModelIfNeeded(into: system)
    }

    /// A replacement can also arrive from an edit observer. Removing the
    /// active group while AppKit is invoking it unbalances the undo stack.
    func resetForReplacement() {
        if isUndoing || isRedoing {
            resetAfterReplay = true
        } else {
            removeAllActions()
        }
    }

    private func finishReplay() {
        guard resetAfterReplay, !isUndoing, !isRedoing else { return }
        resetAfterReplay = false
        removeAllActions()
    }
}
