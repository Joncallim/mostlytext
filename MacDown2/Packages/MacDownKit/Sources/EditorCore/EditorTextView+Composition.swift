import AppKit

/// Marked input can bypass ordinary change notifications. When composition ends,
/// reconcile the line index, selections and binding before the next edit or Undo.
public extension EditorTextView {
    override func keyDown(with event: NSEvent) {
        owningSystem?.cancelPendingExternalViewport()
        guard event.keyCode == 51, hasMarkedText(),
              event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift, .function]),
              markedBackspace == nil, let system = owningSystem else {
            let movement = KeyboardColumnMove(self)
            super.keyDown(with: event)
            movement?.reveal(in: self)
            return
        }
        // AppKit can commit the accent, then delete it with no mark.
        // Both callbacks belong to this one decision about the document.
        let input = MarkedInputOwner(system: system, storage: textStorage, delegate: delegate,
                                     generation: markedStorageGeneration)
        markedBackspace = input
        withMarkedInsertion { super.keyDown(with: event) }
        markedBackspace = nil
        guard input.stillOwns(self), !hasMarkedText() else { return }
        if markedStorageGeneration == input.generation {
            system.compositionDidEnd()
        } else if let coordinator = delegate as? EditorView.Coordinator,
                  coordinator.system === system, let model = coordinator.textBinding?.wrappedValue,
                  model.isExactlyEqual(to: system.text) {
            // A callback replaced both sides. Record only their agreement so
            // the next key need not wait for SwiftUI to render the replacement.
            coordinator.noteSynced(model)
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
        if wasComposing, !hasMarkedText(), markedBackspace == nil {
            owningSystem?.compositionDidEnd()
        }
    }

    override func unmarkText() {
        let wasComposing = hasMarkedText()
        withMarkedInsertion { super.unmarkText() }
        if wasComposing, markedBackspace == nil {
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

extension EditorTextSystem {
    var isHandlingMarkedBackspace: Bool {
        (textView as? EditorTextView)?.markedBackspace != nil
    }
}

extension EditorTextView {
    /// AppKit can reenter during a commit or deletion. Never carry the
    /// operation across a replacement or to a different editor.
    struct MarkedInputOwner {
        let system: EditorTextSystem
        let storage: NSTextStorage?
        let delegate: (any NSTextViewDelegate)?
        let generation: UInt64

        @MainActor func stillOwns(_ view: EditorTextView) -> Bool {
            view.owningSystem === system && view.textStorage === storage && view.delegate === delegate
        }

        @MainActor func isCurrent(in view: EditorTextView) -> Bool {
            stillOwns(view) && view.markedStorageGeneration == generation
        }
    }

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

    /// insertText can commit a conversion without calling unmarkText.
    /// AppKit already publishes the edit. Finish the outstanding composition
    /// only if the same document still owns it after that callback.
    func withCommittedText(replacing range: NSRange, _ operation: () -> Void) {
        guard markedBackspace == nil, hasMarkedText(), let system = owningSystem else {
            withMarkedInsertion(replacing: range, operation)
            return
        }
        let input = MarkedInputOwner(system: system, storage: textStorage, delegate: delegate,
                                     generation: markedStorageGeneration)
        let settlement = system.composition.settlement
        withMarkedInsertion(replacing: range, operation)
        guard input.isCurrent(in: self), !hasMarkedText(),
              system.composition.settlement == settlement else { return }
        system.finishPublishedComposition()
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
