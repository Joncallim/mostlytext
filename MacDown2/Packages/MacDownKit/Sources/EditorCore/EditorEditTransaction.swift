import AppKit
import Foundation

/// One disjoint text replacement, expressed in the *pre-edit* text's UTF-16
/// coordinates.
public struct TextReplacement: Sendable, Equatable {
    public let range: NSRange
    public let replacementText: String

    public init(range: NSRange, replacementText: String) {
        self.range = range
        self.replacementText = replacementText
    }
}

/// One disjoint multi-range text replacement applied as exactly one native
/// edit sequence, one undo group, one document-change publication —
/// generalizing the three existing hand-rolled one-edit patterns
/// (`applyDocumentReplacement`, `applyExternalReplacement`,
/// `applyAssistOutcome`) to N simultaneous, non-overlapping ranges. N == 1
/// is a valid, and encouraged, use of this type — it is the new general
/// case, not a multi-cursor-only special case.
public struct EditorEditTransaction: Sendable {
    /// Must be non-overlapping. Construction does not itself sort/validate
    /// (callers already produce these in a known order from an
    /// `EditorSelectionSet`); `EditorTextSystem.apply(_:)` validates the
    /// whole set atomically via `EditorEditTransaction.validate(_:documentLength:)`
    /// before applying anything, and separately enforces the
    /// highest-to-lowest application order.
    public let replacements: [TextReplacement]
    public let undoActionName: String?

    /// The `EditorSelectionSet` to install after applying, expressed in
    /// *post-edit* offsets. The caller computes this; the transaction does
    /// not guess caret placement (mirroring `applyExternalReplacement`'s
    /// existing "caller passes explicit range" discipline). Passing `nil`
    /// while `EditorTextSystem.storedSelectionSet` still holds an active
    /// multi-selection (§6.9, §6.10) would leave that cache's correctness
    /// resting entirely on `EditorView.Coordinator.textViewDidChangeSelection`'s
    /// reactive invalidation rather than an explicit guarantee — every
    /// current caller (`EditorTextSystem+MultiCursor.swift`) always supplies
    /// a value, so this is a latent risk for a future caller to be aware
    /// of, not a live bug (confirmed by a hostile review of PR #129).
    public let resultingSelection: EditorSelectionSet?

    public init(
        replacements: [TextReplacement],
        undoActionName: String? = nil,
        resultingSelection: EditorSelectionSet? = nil
    ) {
        self.replacements = replacements
        self.undoActionName = undoActionName
        self.resultingSelection = resultingSelection
    }

    /// Validates the ENTIRE set as one atomic unit: every replacement must
    /// have a non-negative location/length and fit within `documentLength`,
    /// and the set as a whole must be pairwise non-overlapping (touching is
    /// fine — two selections that merely share a boundary remain distinct,
    /// matching `EditorSelectionSet`'s own convention) with no two
    /// zero-length replacements at the exact same location (an
    /// unresolvable "duplicate simultaneous insert" ambiguity). Returns
    /// `true` only if every replacement is individually and jointly valid —
    /// there is no partial result, because a transaction represents one
    /// atomic user command: a malformed member invalidates the whole
    /// command, not just itself.
    ///
    /// Pure and build-configuration-independent: unlike
    /// `EditorTextSystem.apply(_:)`'s own `assertionFailure` diagnostic
    /// (Debug-fatal, a no-op in Release, and therefore untestable in a
    /// normal Debug test run without crashing the test process), this
    /// validation logic runs unconditionally in every configuration, so
    /// "malformed input mutates nothing" is directly unit-testable rather
    /// than merely asserted in a comment.
    static func validate(_ replacements: [TextReplacement], documentLength: Int) -> Bool {
        for replacement in replacements {
            guard isIndividuallyValid(replacement, documentLength: documentLength) else {
                return false
            }
        }
        // `zip(sorted, sorted.dropFirst())` naturally yields zero pairs for
        // an empty or single-element array — no index/range arithmetic, and
        // therefore no zero/one-element special case to get wrong (unlike
        // an earlier version of this function, which crashed on `1 ..< 0`
        // for an empty set).
        let sorted = replacements.sorted(by: Self.isAscending)
        for (previous, current) in zip(sorted, sorted.dropFirst()) {
            guard areDisjoint(previous, current) else {
                return false
            }
        }
        return true
    }

    /// Ascending by location, a zero-length insert BEFORE a non-empty replacement at the same offset. Sorting by
    /// location alone left such a tie in input order: one order applied the replacement first and the insert landed
    /// inside the new text (`"01234BA56789…"`, characters 5–7 surviving the "replace"); the other order tripped the
    /// "overlapping" assertion.
    static func isAscending(_ lhs: TextReplacement, _ rhs: TextReplacement) -> Bool {
        if lhs.range.location != rhs.range.location {
            return lhs.range.location < rhs.range.location
        }
        return lhs.range.length < rhs.range.length
    }

    /// Non-negative location/length, no `location + length` overflow, and
    /// the resulting end within `documentLength`.
    private static func isIndividuallyValid(_ replacement: TextReplacement, documentLength: Int) -> Bool {
        let location = replacement.range.location
        let length = replacement.range.length
        guard location >= 0, length >= 0 else { return false }
        let (end, overflowed) = location.addingReportingOverflow(length)
        guard !overflowed, end <= documentLength else { return false }
        return true
    }

    /// `previous`/`current` must already be sorted ascending by location.
    /// Touching (previous's end exactly equal to current's start) is
    /// allowed — two selections that merely share a boundary remain
    /// distinct, matching `EditorSelectionSet`'s own convention. Two
    /// zero-length replacements at the exact same location are rejected as
    /// an unresolvable "duplicate simultaneous insert" ambiguity, even
    /// though that case would otherwise read as "touching."
    private static func areDisjoint(_ previous: TextReplacement, _ current: TextReplacement) -> Bool {
        let previousEnd = previous.range.location + previous.range.length
        let isDuplicateZeroLength = current.range.length == 0
            && previous.range.length == 0
            && current.range.location == previous.range.location
        return current.range.location >= previousEnd && !isDuplicateZeroLength
    }

    /// For each replacement (ascending by pre-edit location), the
    /// zero-length caret range immediately after its own replacement text,
    /// adjusted for the cumulative length delta of every earlier
    /// (lower-offset) replacement — `apply(_:)` applies highest-offset-to-
    /// lowest, so a lower-offset replacement's own resulting position is
    /// never shifted by a higher one, but a HIGHER-offset caret's final
    /// position must account for every LOWER-offset replacement's own
    /// length change already having landed first. Two carets that converge
    /// on the same offset (e.g. two adjacent single-character deletes)
    /// collapse to one caret when passed through `EditorSelectionSet`'s own
    /// duplicate-caret merge rule — never a crash or a silently-dropped
    /// cursor. Used by any multi-range command (§7.2's multi-cursor typing
    /// and delete, Slice 3a) that wants "one caret per replacement,
    /// positioned where a human would expect after that edit" rather than
    /// hand-computing the offset arithmetic at each call site.
    static func resultingCaretRanges(for replacements: [TextReplacement]) -> [NSRange] {
        let sorted = replacements.sorted(by: Self.isAscending)
        var delta = 0
        return sorted.map { replacement in
            let shiftedLocation = replacement.range.location + delta
            let insertedLength = (replacement.replacementText as NSString).length
            delta += insertedLength - replacement.range.length
            return NSRange(location: shiftedLocation + insertedLength, length: 0)
        }
    }
}

public extension EditorTextSystem {
    /// Applies every replacement highest-offset-to-lowest (so an earlier
    /// offset's meaning is never invalidated by a later replacement already
    /// having shifted the text), inside one `breakUndoCoalescing()`/
    /// `setActionName`/`breakUndoCoalescing()` bracket, with
    /// `isPerformingEditingAssist` raised for the whole transaction —
    /// exactly `applyExternalReplacement`'s existing shape, generalized to
    /// N ranges.
    ///
    /// A transaction is one atomic user command, so an invalid member
    /// (out-of-bounds, overlapping, or a duplicate zero-length edit at the
    /// same location) invalidates the WHOLE command, not just that one
    /// entry — this is a programmer error: `assertionFailure` traps
    /// immediately in Debug builds (loud, for development), but — unlike
    /// `precondition`, which traps in Release too — is a no-op in a
    /// standard optimized Release build, so execution falls through and
    /// returns having mutated nothing: no text change, no selection change,
    /// no undo entry, no publication. "Failing closed" this way, rather
    /// than terminating or partially applying, matches this codebase's
    /// established discipline for other malformed input (e.g.
    /// `FileStore`'s decode failures).
    func apply(_ transaction: EditorEditTransaction) {
        apply(transaction, reportsInvalidAsAssertionFailure: true)
    }

    /// The real implementation behind `apply(_:)`. `assertionFailure` traps
    /// as soon as it runs, so a Debug test that deliberately triggered it
    /// could never observe "and afterward nothing was mutated" in that same
    /// process — `swift test` builds Debug by default, where the trap fires
    /// immediately. `reportsInvalidAsAssertionFailure` exists
    /// solely as an `internal` (not `public`) testing seam so
    /// `EditorEditTransactionTests` can exercise the "reject the whole
    /// transaction, mutate nothing" contract against a REAL mounted
    /// `NSTextView` without that trap — every real call site, in every app
    /// build configuration, goes through `apply(_:)` above and always gets
    /// `true`; this parameter can never be set to `false` from outside this
    /// module, so the production Debug-fatal contract is not weakened.
    internal func apply(
        _ transaction: EditorEditTransaction,
        reportsInvalidAsAssertionFailure: Bool,
        preservingSelection: Bool = false
    ) {
        guard !transaction.replacements.isEmpty else { return }
        let documentLength = textView.textStorage?.length ?? 0
        guard EditorEditTransaction.validate(transaction.replacements, documentLength: documentLength) else {
            if reportsInvalidAsAssertionFailure {
                assertionFailure(
                    "EditorEditTransaction contains an out-of-bounds, overlapping, or duplicate-zero-length replacement"
                )
            }
            return
        }
        // For example, replacing every line start with an empty string
        // must not splice the intervening text or discard the Redo stack.
        guard transaction.replacements.contains(where: { $0.range.length > 0 || !$0.replacementText.isEmpty })
        else { return }
        let ordered = transaction.replacements.sorted { EditorEditTransaction.isAscending($1, $0) }

        // The combined edit covers all gaps between changes. Native Undo
        // would select that whole span. Individual edits also lose all but
        // one range. Keep the authored ranges on both sides of the group.
        let before = selectionSet
        let keepRanges = preservingSelection || before.isMultiple || ordered.count > 1
        if keepRanges {
            guard textView.isEditable, !textView.hasMarkedText(), !history.adoptPendingReplacement() else { return }
        }
        let generation = history.replacementGeneration
        let observer = textView.delegate as? EditorView.Coordinator
        let scrollRevision = observer?.editScrollRevision
        perform(transaction, descending: ordered, selectionToRestore: keepRanges ? before : nil)
        // Preview ignores intermediate reports while an edit is running.
        // The reveal of the primary range happens inside that same interval.
        // Read the actual viewport after all replacements and history writes.
        if let observer, observer.editScrollRevision != scrollRevision,
           let result = transaction.resultingSelection, result.isMultiple,
           history.replacementGeneration == generation, canApplyCommandEdit,
           textView.window?.firstResponder === textView, selectionSet == result,
           textView.delegate === observer, observer.system === self {
            observer.reportSettledReadingPosition(in: self)
        }
    }

    private func perform(
        _ transaction: EditorEditTransaction,
        descending ordered: [TextReplacement],
        selectionToRestore: EditorSelectionSet?
    ) {
        let generation = history.replacementGeneration
        textView.breakUndoCoalescing()
        if let selectionToRestore {
            history.recordSelection(selectionToRestore, onUndo: true)
            guard generation == history.replacementGeneration else { return }
        }
        isPerformingEditingAssist = true
        defer { isPerformingEditingAssist = false }

        if ordered.count > Self.spliceThreshold {
            applySpliced(ordered)
        } else {
            applyPerRange(ordered)
        }

        // A binding replacement can reset the document from inside
        // insertText. Even a range that still fits belongs to the old text.
        guard generation == history.replacementGeneration else { return }
        if let resultingSelection = transaction.resultingSelection {
            // Routed through `selectionSet`'s setter, not
            // `textView.selectedRanges` directly, so the cached
            // `storedSelectionSet` (§6.9's selection-source-of-truth
            // design) stays correct — including a non-zero `primaryIndex`
            // — for whatever reads `selectionSet` next, not just AppKit's
            // own range array.
            restoreTransactionSelection(Self.clamped(resultingSelection, toLength: textView.textStorage?.length ?? 0))
        }
        guard generation == history.replacementGeneration else { return }
        if selectionToRestore != nil {
            history.recordSelection(selectionSet, onUndo: false)
        }
        if let undoActionName = transaction.undoActionName, undoManager.canUndo {
            undoManager.setActionName(undoActionName)
        }
        textView.breakUndoCoalescing()
    }
}

private extension EditorTextSystem {
    /// Each `insertText` call independently posts AppKit's text-change notification; without suppression
    /// `textDidChange` would publish the (still mid-transaction) binding value once per range instead of once for
    /// the whole command. Suppress every call but the last.
    func applyPerRange(_ ordered: [TextReplacement]) {
        isApplyingMultiRangeTransaction = ordered.count > 1
        defer { isApplyingMultiRangeTransaction = false }
        let generation = history.replacementGeneration
        for (index, replacement) in ordered.enumerated() {
            guard generation == history.replacementGeneration else { return }
            if index == ordered.count - 1 {
                isApplyingMultiRangeTransaction = false
            }
            textView.insertText(replacement.replacementText, replacementRange: replacement.range)
        }
    }
}

extension EditorTextSystem {
    /// A transform computes its resulting selection from pre-edit geometry; a
    /// selection that included a terminator the edit relocated can end past the
    /// new text. AppKit clamps a single range, but the cached multi-selection
    /// would keep the out-of-bounds range (and make later multi-cursor edits
    /// fail closed), so clamp here.
    static func clamped(_ selection: EditorSelectionSet, toLength length: Int) -> EditorSelectionSet {
        guard selection.ranges.contains(where: { NSMaxRange($0) > length || $0.location > length }) else {
            return selection
        }
        let ranges = selection.ranges.map { range -> NSRange in
            let location = min(max(0, range.location), length)
            return NSRange(location: location, length: min(range.length, length - location))
        }
        return EditorSelectionSet(ranges: ranges, primaryIndex: selection.primaryIndex)
    }
}
