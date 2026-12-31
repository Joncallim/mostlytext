import AppKit

/// One history per document. A new binding value may arrive before the
/// next SwiftUI render. AppKit must never replay the previous text in it.
@MainActor
final class EditorUndoManager: UndoManager {
    weak var system: EditorTextSystem?
    private var resetAfterReplay = false
    private var lastSelectionEditRevision: UInt64?
    private(set) var replacementGeneration: UInt64 = 0

    override func undo() {
        guard !adoptPendingReplacement() else { return }
        super.undo()
        finishReplay()
    }

    override func redo() {
        guard !adoptPendingReplacement() else { return }
        // AppKit replays character edits without invoking paste(_:).
        // Let a growing insertion settle its actual final caret once
        // the native group has finished, preserving any newer navigation.
        if let system, let view = system.textView as? EditorTextView {
            system.withNativeInsertion(in: view, replay: true) { super.redo() }
        } else {
            super.redo()
        }
        finishReplay()
    }

    /// Native history restores the text of each replacement. The selection
    /// can include separate matches or carets on untouched lines. Bracket
    /// the text actions so the original ranges run last on Undo and the new
    /// ones last on Redo, even if another edit shares the group.
    func recordSelection(_ selection: EditorSelectionSet, onUndo: Bool) {
        guard isUndoRegistrationEnabled, !resetAfterReplay,
              let view = system?.textView, view.allowsUndo, view.undoManager === self else { return }
        if !onUndo, !isUndoing, !isRedoing {
            lastSelectionEditRevision = system?.editRevision
        }
        registerUndo(withTarget: self) { history in
            guard let system = history.system, !history.resetAfterReplay else { return }
            history.recordSelection(selection, onUndo: onUndo)
            guard history.isUndoing == onUndo,
                  let length = system.textView.textStorage?.length,
                  selection.ranges.allSatisfy({ NSMaxRange($0) <= length }) else { return }
            system.restoreTransactionSelection(selection)
        }
    }

    /// A later native edit in the same group may leave the edited range
    /// selected when replayed in an inactive window. Preserve the actual
    /// endpoint of that edit too. Navigation alone must not change it.
    override func endUndoGrouping() {
        if groupingLevel == 1 {
            if let lastSelectionEditRevision, let system, system.editRevision != lastSelectionEditRevision,
               !isUndoing, !isRedoing, canUndo {
                recordSelection(system.selectionSet, onUndo: false)
            }
            lastSelectionEditRevision = nil
        }
        super.endUndoGrouping()
    }

    override func removeAllActions() {
        lastSelectionEditRevision = nil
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
