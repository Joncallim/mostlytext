import AppKit

/// IME / dead-key composition. AppKit reports none of the marked-text edits through `didChange`, so the editor's
/// derived state (line index, multi-cursor cache, the SwiftUI binding) has to be repaired when a composition ends,
/// and Undo/Redo must not run against text that holds a marked range its undo records know nothing about.
public extension EditorTextView {
    override func keyDown(with event: NSEvent) {
        owningSystem?.cancelPendingExternalViewport()
        if markedInsertion != nil, hasMarkedText(), event.keyCode == 51,
           event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift, .function]) {
            // Backspace can commit a dead key and delete it in the
            // same event. Let the input method finish both callbacks
            // before deciding whether the tab has an edit to undo.
            withMarkedInsertion { super.keyDown(with: event) }
        } else {
            super.keyDown(with: event)
        }
    }

    /// Setting empty marked text (backspacing a pinyin composition down to nothing) ends the composition without
    /// an `unmarkText` call.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let wasComposing = hasMarkedText()
        if !wasComposing {
            selectionBeforeMark = owningSystem?.selectionSet.primaryRange ?? self.selectedRange()
            owningSystem?.cancelPendingExternalViewport()
        }
        if !wasComposing, markedInsertion == nil,
           self.selectedRange().length == 0, selectedRanges.count == 1,
           replacementRange.location == NSNotFound || replacementRange == self.selectedRange(),
           allowsUndo, undoManager?.isUndoRegistrationEnabled == true,
           let length = textStorage?.length {
            breakUndoCoalescing()
            markedInsertion = MarkedInsertion(sourceLength: length)
        }
        withMarkedInsertion(replacing: replacementRange, settingMark: true) {
            super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        }
        if wasComposing, !hasMarkedText() {
            owningSystem?.compositionDidEnd()
        }
    }

    override func unmarkText() {
        let wasComposing = hasMarkedText()
        withMarkedInsertion { super.unmarkText() }
        if wasComposing {
            owningSystem?.compositionDidEnd()
        }
    }

    /// Ends an active composition by removing its marked text.
    internal func cancelComposition() {
        guard hasMarkedText() else { return }
        setMarkedText(
            "",
            selectedRange: NSRange(location: 0, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        unmarkText()
    }
}

extension EditorTextView {
    /// The first marked insertion already registers typing and erases Redo.
    /// Collect AppKit's own operations privately until the insertion commits.
    /// Selection replacement retains its ordinary AppKit deletion semantics.
    @MainActor
    final class MarkedInsertion {
        let sourceLength: Int
        let actions = UndoManager()
        var replacedOutsideMark = false

        init(sourceLength: Int) {
            self.sourceLength = sourceLength
            actions.groupsByEvent = false
            actions.beginUndoGrouping()
        }
    }

    func withMarkedInsertion(replacing range: NSRange? = nil, settingMark: Bool = false, _ operation: () -> Void) {
        if settingMark || markedLines != nil {
            trackMarkedLines { withInputUndo(replacing: range, operation) }
        } else {
            withInputUndo(replacing: range, operation)
        }
    }

    private func withInputUndo(replacing range: NSRange?, _ operation: () -> Void) {
        if let range, range.location != NSNotFound, range.length > 0, range != markedRange() {
            markedInsertion?.replacedOutsideMark = true
        }
        guard let pending = markedInsertion, inputUndoManager == nil else {
            operation()
            return
        }
        inputUndoManager = pending.actions
        operation()
        inputUndoManager = nil
        // A delegate can replace the entire document reentrantly from
        // insertText. No action from the old storage can enter the new tab.
        guard markedInsertion === pending else {
            pending.actions.endUndoGrouping()
            return
        }
        guard !hasMarkedText() else { return }
        markedInsertion = nil
        breakUndoCoalescing()
        pending.actions.endUndoGrouping()
        guard pending.actions.canUndo,
              pending.replacedOutsideMark || textStorage?.length != pending.sourceLength else { return }
        registerMarkedInsertion(pending.actions, redo: false)
    }

    func discardMarkedInsertion() {
        markedStorageGeneration &+= 1
        markedLines = nil
        guard let pending = markedInsertion else { return }
        markedInsertion = nil
        breakUndoCoalescing()
        // An in-flight input callback closes its own group on return.
        if inputUndoManager == nil {
            pending.actions.endUndoGrouping()
        }
    }

    private func registerMarkedInsertion(_ actions: UndoManager, redo: Bool) {
        undoManager?.registerUndo(withTarget: self) { view in
            let storage = view.markedStorageGeneration
            view.inputUndoManager = actions
            if redo {
                actions.redo()
            } else {
                actions.undo()
            }
            view.inputUndoManager = nil
            // A replacement inside the callback cleared the tab's history.
            // Do not register an inverse against the replacement.
            guard storage == view.markedStorageGeneration else { return }
            view.registerMarkedInsertion(actions, redo: !redo)
        }
    }
}
