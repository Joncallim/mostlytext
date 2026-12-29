import AppKit

// MARK: - Line-reordering transform commands (EPIC-22 §6.13, Slice 4c-i)

/// Thin adapters wiring the line commands to the live text
/// system: fetch the live text/line-index/selection, delegate, apply. Not
/// format-restricted (mirrors Add/Remove Cursor Above/Below and Select
/// Next/All Occurrence, §6.9/§6.10) — these are general editing commands,
/// not Markdown-specific ones.
public extension EditorTextSystem {
    /// Returns `false` (does nothing) when `assistTextSource` is
    /// unavailable or the transform itself reports a no-op (a boundary
    /// case, e.g. Move Up already at document start) — matching every other
    /// command-bridge method's established `@discardableResult` contract in
    /// this codebase.
    @discardableResult
    func duplicateLines() -> Bool {
        performLineTransform(EditorLineTransforms.duplicateLinesTransaction)
    }

    @discardableResult
    func deleteLines() -> Bool {
        performLineTransform(EditorLineTransforms.deleteLinesTransaction)
    }

    @discardableResult
    func moveLinesUp() -> Bool {
        performLineTransform(EditorLineTransforms.moveLinesUpTransaction, preservingSelection: true)
    }

    @discardableResult
    func moveLinesDown() -> Bool {
        performLineTransform(EditorLineTransforms.moveLinesDownTransaction, preservingSelection: true)
    }

    @discardableResult
    func joinLines() -> Bool {
        performLineTransform(EditorLineTransforms.joinLinesTransaction)
    }

    @discardableResult
    func sortLines() -> Bool {
        performLineTransform(EditorTextTransforms.sortLinesTransaction, preservingSelection: true)
    }

    @discardableResult
    func dedupeLines() -> Bool {
        performLineTransform(EditorTextTransforms.dedupeLinesTransaction, preservingSelection: true)
    }

    /// Native history sees only the edited blocks. Save the actual selections
    /// when a command moves them or leaves a separate group untouched.
    private func performLineTransform(
        _ transform: (NSString, EditorLineIndex, EditorSelectionSet) -> EditorEditTransaction?,
        preservingSelection: Bool = false
    ) -> Bool {
        guard canApplyCommandEdit else { return false }
        if preservingSelection, !textView.isEditable || history.adoptPendingReplacement() {
            return false
        }
        guard let text = assistTextSource else { return false }
        let generation = history.replacementGeneration
        let before = selectionSet
        guard let transaction = transform(text, lineIndex, before) else { return false }
        if preservingSelection {
            history.recordLineSelection(before, onUndo: true)
            guard history.replacementGeneration == generation else { return false }
        }
        apply(transaction)
        guard history.replacementGeneration == generation else { return false }
        if preservingSelection {
            history.recordLineSelection(selectionSet, onUndo: false)
        }
        return true
    }
}
