import AppKit

/// Scoped to one native Paste or Redo on a single selection.
@MainActor
final class EditorInsertionReveal {
    var jump: NSRange?
    private(set) var insertedEnd: Int?

    /// The first observer of the changed text can run before the
    /// coordinator advances its revision. An actual subsequent character
    /// edit invalidates that jump, including an equal-length replacement.
    func trackEdits(in view: EditorTextView, storage: NSTextStorage, _ perform: () -> Void) {
        let token = NotificationCenter.default.addObserver(
            forName: NSTextStorage.willProcessEditingNotification, object: storage, queue: nil
        ) { [weak view] _ in
            MainActor.assumeIsolated {
                guard let storage = view?.textStorage, storage.editedMask.contains(.editedCharacters) else { return }
                self.jump = nil
                let edit = storage.editedRange
                self.insertedEnd = storage.changeInLength > 0 && edit.location != NSNotFound ? NSMaxRange(edit) : nil
            }
        }
        defer { NotificationCenter.default.removeObserver(token) }
        perform()
    }
}

// MARK: - Multi-range selection (EPIC-22 §6.9, §6.10, §7.1, Slices 3a/3b-i)

public extension EditorTextSystem {
    /// The current selection, as the plural sibling of `selectedRange`
    /// (`EditorTextSystem+Scroll.swift`), which remains unchanged and keeps
    /// returning `textView.selectedRange()` — confirmed empirically (against
    /// a real mounted text view, in `EditorMultiSelectionTests`) that
    /// AppKit's own single-range accessor always agrees with the first
    /// (topmost) entry of `selectedRanges`, the same range this type's own
    /// from-AppKit reconstruction below treats as primary by default.
    ///
    /// AppKit does not record which range is primary. It can also
    /// report a bare caret and a word without drawing the word. Use
    /// the native primary and draw the other targets ourselves for
    /// a set that includes any caret. See the mounted controls in
    /// planning/downstream/evidence/document-save-2026-12-23.
    ///
    /// Keeping that cache correct requires actively invalidating it whenever
    /// selection changes through any path other than this property's own
    /// setter — an independent hostile review of PR #129 found, by hand-
    /// tracing a real sequence, that relying ONLY on a reactive "does the
    /// cache still match AppKit" check in this getter is not enough: after
    /// the setter's own AppKit-collapse-revert leaves `textView.selectedRanges`
    /// showing just the primary, ANY later, unrelated event that happens to
    /// return the live selection to that exact same primary offset (the
    /// user clicking away and back, an outline jump-back, an unrelated
    /// `EditorTextSystem+Scroll.swift` `selectedRange`/`revealSelection`
    /// call, undo) would satisfy this getter's own `liveRanges ==
    /// [cached.primaryRange]` check and wrongly resurrect a stale secondary
    /// caret that has nothing to do with the user's current intent — and,
    /// via `EditorTextSystem+MultiCursor.swift`'s `applyMultiCursorInsert`,
    /// could fan an ordinary keystroke out to that phantom location too.
    ///
    /// The actual fix is proactive, not reactive:
    /// `EditorView.Coordinator.textViewDidChangeSelection` calls
    /// `invalidateStoredSelectionSetIfStale()` on every selection-changed
    /// notification EXCEPT while `isUpdatingSelectionSet` is true (i.e.
    /// except for the notifications this property's own setter posts while
    /// writing), so any selection change through any other path clears a
    /// now-stale cache before a later coincidental match could ever
    /// resurrect it. `setText`/`replaceTextFromExternal` (whole-document
    /// replacement) also explicitly clear it, for the same reason
    /// (offsets from a previous document are never valid for a new one,
    /// even if a coincidental primary match would otherwise pass).
    ///
    /// This getter's own two-condition check on `storedSelectionSet` below
    /// remains as defense in depth — by the time the proactive invalidation
    /// above is in place, the cache should already be `nil` whenever it
    /// would otherwise be stale, but the check costs nothing extra and
    /// guards against a gap in that proactive coverage the getter's own
    /// logic doesn't yet know about:
    /// 1. `cached.ranges == liveRanges` — the write fully survived AppKit's
    ///    own representation (a genuine, non-touching multi-*selection*,
    ///    e.g. what Select-All-Occurrence/Slice 3c produces), so the cache
    ///    is exactly what AppKit itself also reports, including a non-zero
    ///    `primaryIndex`.
    /// 2. `liveRanges == [cached.primaryRange]` — the setter's own write
    ///    could not fully survive (a bare caret beyond the first, or a
    ///    touching pair, silently collapsed/merged by AppKit) and
    ///    correctly reverted AppKit's visible state to just the primary
    ///    range; the cache is still the correct, full-fidelity model,
    ///    AppKit just cannot display all of it natively —
    ///    `EditorTextView`'s own secondary-caret drawing pass (§6.10,
    ///    Slice 3b-i) is what makes the rest visible.
    var selectionSet: EditorSelectionSet {
        get {
            let liveRanges = textView.selectedRanges.map(\.rangeValue)
            let length = assistTextSource?.length ?? (textView.string as NSString).length
            // A text edit that leaves the primary range unchanged (forward-delete at the caret, Replace All
            // further down) also leaves the cache, whose other carets are then past the end of the text.
            if let cached = storedSelectionSet,
               cached.ranges.allSatisfy({ NSMaxRange($0) <= length }),
               cached.ranges == liveRanges || liveRanges == [cached.primaryRange] {
                return cached
            }
            return EditorSelectionSet(selectedRanges: textView.selectedRanges) ??
                EditorSelectionSet(single: selectedRange)
        }
        set {
            cancelPendingExternalViewport()
            isUpdatingSelectionSet = true
            defer { isUpdatingSelectionSet = false }
            storedSelectionSet = newValue
            // A round trip through selectedRanges cannot tell us that
            // AppKit actually painted the words next to a bare caret.
            let includesCaret = newValue.isMultiple && newValue.ranges.contains { $0.length == 0 }
            if !includesCaret {
                textView.selectedRanges = newValue.asNSValueArray
            }
            // AppKit may merge touching ranges. Fall back to the
            // primary in that case too. Keep every edit target above.
            if includesCaret || (newValue.isMultiple && textView.selectedRanges.map(\.rangeValue) != newValue.ranges) {
                textView.selectedRanges = [NSValue(range: clampedToLiveText(newValue.primaryRange))]
            }
            invalidateCurrentLinePresentation()
        }
    }

    /// A native replacement spanning many matches can reveal its far
    /// endpoint. Keep the active editor on the authored primary. The
    /// guarded reveal runs in this command and leaves no queued scroll.
    internal func restoreTransactionSelection(_ selection: EditorSelectionSet) {
        selectionSet = selection
        guard selection.isMultiple, textView.window?.firstResponder === textView,
              !isDetachedFromEditorView, !textView.hasMarkedText(),
              selectionSet == selection else { return }
        // On an unwrapped row, even the initial edit can leave the primary
        // beyond the current document width. Retain its identity through layout.
        let followPrimary = undoManager.isUndoing || undoManager.isRedoing || textView.isHorizontallyResizable
        revealSource(selection.primaryRange, restoring: followPrimary ? selection : nil)
    }

    /// AppKit delivers text changes during Paste and Redo. A jump, replacement
    /// or detachment inside that callback supersedes this reveal even
    /// if the next caret is at the same offset in the same window.
    internal func withNativeInsertion(in view: EditorTextView, replay: Bool = false, _ perform: () -> Void) {
        guard let scroll = scrollView, let window = view.window, window.firstResponder === view,
              !view.hasMarkedText(), !selectionSet.isMultiple, !isDetachedFromEditorView,
              let storage = view.textStorage else {
            perform()
            return
        }
        let originalLength = storage.length
        let before = view.selectedRange()
        let revision = contentRevision
        let request = EditorInsertionReveal()
        pendingInsertionReveal = request
        request.trackEdits(in: view, storage: storage, perform)
        guard pendingInsertionReveal === request, self === view.owningSystem,
              scrollView === scroll, view.window === window, !isDetachedFromEditorView,
              !view.hasMarkedText(), view.textStorage === storage else { return }

        // The first command can precede SwiftUI's first update at the
        // actual window height. Resolve its inset before measuring the row.
        if contentRevision != revision, window.firstResponder === view {
            refreshConfiguredOverscroll()
        }
        let selection = selectionSet
        let caret = selection.primaryRange
        guard pendingInsertionReveal === request, scrollView === scroll, view.window === window,
              self === view.owningSystem, !isDetachedFromEditorView, view.textStorage === storage,
              !view.hasMarkedText() else { return }
        pendingInsertionReveal = nil
        if let jump = request.jump {
            revealSource(jump, restoring: nil)
            return
        }
        guard window.firstResponder === view, contentRevision != revision,
              !selection.isMultiple, caret.length == 0 else { return }
        if replay {
            // The user can move the caret before Redo. The saved edit
            // still targets its original range, not that newer selection.
            guard storage.length > originalLength, caret.location == request.insertedEnd else { return }
        } else {
            guard caret.location > before.location,
                  storage.length - caret.location == originalLength - NSMaxRange(before) else { return }
        }
        revealSource(caret, restoring: selection)
    }

    /// A single selection is deliberate even if AppKit was already
    /// displaying just the primary of a larger set. Navigation callers
    /// still own the reveal and must not cancel it through a public setter.
    internal func selectSingleRange(_ range: NSRange) {
        let hadSecondary = storedSelectionSet?.isMultiple == true
        storedSelectionSet = nil
        textView.setSelectedRange(range)
        if hadSecondary {
            invalidateCurrentLinePresentation()
        }
    }

    /// Called by `EditorView.Coordinator.textViewDidChangeSelection` for
    /// every selection-changed notification the setter above did not itself
    /// post (`isUpdatingSelectionSet` guards that distinction). Clears
    /// `storedSelectionSet` once it no longer matches what `selectionSet`'s
    /// own getter would still trust, so a later coincidental match can never
    /// resurrect it — see `selectionSet`'s own doc comment for the exact
    /// failure this prevents.
    func invalidateStoredSelectionSetIfStale() {
        guard let cached = storedSelectionSet else { return }
        let liveRanges = textView.selectedRanges.map(\.rangeValue)
        guard cached.ranges != liveRanges, liveRanges != [cached.primaryRange] else { return }
        storedSelectionSet = nil
    }
}
