import AppKit

/// One history per document. A new binding value may arrive before the
/// next SwiftUI render. AppKit must never replay the previous text in it.
@MainActor
final class EditorUndoManager: UndoManager {
    weak var system: EditorTextSystem?
    private var resetAfterReplay = false
    private var lastMoveRevision: UInt64?
    private(set) var replacementGeneration: UInt64 = 0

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

    /// Native history restores the text of the whole swap. Only the
    /// moved lines were selected. Bracket the text actions so the original
    /// ranges run last on Undo and the new ones last on Redo, even when
    /// the caller groups another edit with the move.
    func recordLineMoveSelection(_ selection: EditorSelectionSet, onUndo: Bool) {
        guard isUndoRegistrationEnabled, !resetAfterReplay,
              let view = system?.textView, view.allowsUndo, view.undoManager === self else { return }
        if !onUndo, !isUndoing, !isRedoing {
            lastMoveRevision = system?.editRevision
        }
        registerUndo(withTarget: self) { history in
            guard let system = history.system, !history.resetAfterReplay else { return }
            history.recordLineMoveSelection(selection, onUndo: onUndo)
            guard history.isUndoing == onUndo,
                  let length = system.textView.textStorage?.length,
                  selection.ranges.allSatisfy({ NSMaxRange($0) <= length }) else { return }
            system.selectionSet = selection
        }
    }

    /// A later native edit in the same group may leave the moved range
    /// selected when replayed in an inactive window. Preserve the actual
    /// endpoint of that edit too. Navigation alone must not change it.
    override func endUndoGrouping() {
        if groupingLevel == 1 {
            if let lastMoveRevision, let system, system.editRevision != lastMoveRevision,
               !isUndoing, !isRedoing, canUndo {
                recordLineMoveSelection(system.selectionSet, onUndo: false)
            }
            lastMoveRevision = nil
        }
        super.endUndoGrouping()
    }

    override func removeAllActions() {
        lastMoveRevision = nil
        super.removeAllActions()
    }

    func adoptPendingReplacement() -> Bool {
        guard let system, let coordinator = system.textView.delegate as? EditorView.Coordinator,
              coordinator.system === system else { return false }
        return coordinator.adoptReplacedModelIfNeeded(into: system)
    }

    /// A replacement can also arrive from an edit observer. Removing the
    /// active group while AppKit is invoking it unbalances the undo stack.
    func resetForReplacement() {
        replacementGeneration &+= 1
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
