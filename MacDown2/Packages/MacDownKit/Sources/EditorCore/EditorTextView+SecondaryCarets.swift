import AppKit

/// Multi-caret rendering (§6.9's architecture-correction note, §6.10, Slice
/// 3b-i). Extracted from `EditorTextView.swift` to stay under its
/// file-length budget, matching `EditorTextView+FindHighlights.swift`'s own
/// extraction for the same reason.
extension EditorTextView {
    /// AppKit can leave the visible range unchanged when a click lands
    /// on the primary caret. Such a click still ends a fallback selection.
    func retireFallbackSelection(for event: NSEvent) {
        guard event.type == .leftMouseDown,
              event.modifierFlags.isDisjoint(with: [.option, .command, .shift, .control]),
              !hasMarkedText(), selectedRanges.count == 1,
              let owningSystem, owningSystem.storedSelectionSet?.isMultiple == true
        else { return }
        owningSystem.storedSelectionSet = nil
        owningSystem.invalidateCurrentLinePresentation()
    }

    /// Every caret beyond the primary one lives only in
    /// `EditorTextSystem.selectionSet`, never in `textView.selectedRanges` —
    /// `NSTextView` cannot represent more than one simultaneous zero-length
    /// range there, confirmed empirically, so AppKit's own native
    /// insertion-point rendering only ever shows the primary caret. This
    /// pass draws a solid (deliberately non-blinking — see §6.10 on why
    /// synchronizing a second timer against AppKit's own private blink
    /// cadence is unnecessary complexity for a cosmetic property) vertical
    /// bar at every OTHER caret's position, in the same color AppKit uses
    /// for the real one.
    ///
    /// Uses `NSTextInputClient.firstRect(forCharacterRange:actualRange:)`
    /// (confirmed empirically, against this exact TextKit 2 stack, to
    /// return correct, already-coordinate-converted screen-space rects for
    /// an arbitrary zero-length range) rather than hand-deriving
    /// paragraph-relative line-fragment geometry the way `drawInvisibles`
    /// (`EditorTextView.swift`) must: that manual approach exists there
    /// because it draws MANY glyphs per visible line from one bounded
    /// fragment walk; here there are only ever a handful of explicit,
    /// already-known offsets to resolve, so the built-in, Apple-maintained
    /// API already designed for exactly this (IME candidate-window
    /// positioning) is the lower-risk choice — not re-deriving fragile
    /// geometry math this codebase has already been burned by once
    /// (§6.8/§6.9's own invisibles coordinate-space bug).
    ///
    /// Not viewport-pre-filtered before calling `firstRect` for each
    /// secondary caret, unlike `drawInvisibles`'s bounded fragment walk:
    /// `EditorTextViewSecondaryCaretTests`'s 100-caret stress test measures
    /// this directly against the §11 performance budget rather than
    /// pre-emptively adding an unverified viewport heuristic: this method
    /// is called once per real display pass (not once per keystroke on an
    /// otherwise-unrelated part of the document), and it costs one call to
    /// an already-fast, layout-caching API per caret. If a future, much
    /// larger cursor count is found to actually violate the budget, add
    /// the filter then, informed by a real measurement rather than a guess.
    func drawSecondaryCarets(in dirtyRect: NSRect) {
        guard let owningSystem else { return }
        let selection = owningSystem.selectionSet
        guard selection.isMultiple, !hasMarkedText() else { return }
        if selectedRanges.count == 1 {
            drawMissingSelections(selection, system: owningSystem, in: dirtyRect)
        }
        let secondaryOffsets = selection.ranges.enumerated()
            .filter { index, range in index != selection.primaryIndex && range.length == 0 }
            .map(\.element.location)
        guard !secondaryOffsets.isEmpty, let window else { return }

        let color = insertionPointColor ?? .labelColor
        for offset in secondaryOffsets {
            var actualRange = NSRange(location: NSNotFound, length: 0)
            let screenRect = firstRect(
                forCharacterRange: NSRange(location: offset, length: 0),
                actualRange: &actualRange
            )
            guard actualRange.location != NSNotFound else { continue }
            var viewRect = convert(window.convertFromScreen(screenRect), from: nil)
            viewRect.size.width = max(viewRect.width, 1.5)
            color.setFill()
            NSBezierPath(rect: viewRect).fill()
        }
    }

    /// AppKit can show just the primary when a search selects both
    /// words and bare carets. Highlight any missing words that typing
    /// would replace. Keep this separate from the transient Find overlay.
    private func drawMissingSelections(
        _ selection: EditorSelectionSet, system: EditorTextSystem, in dirtyRect: NSRect
    ) {
        let storage = system.contentStorage
        let origin = textContainerOrigin
        let color = selectedTextAttributes[.backgroundColor] as? NSColor ?? .selectedTextBackgroundColor
        color.withAlphaComponent(0.55).setFill()
        forEachMissingWord(selection, system: system, in: dirtyRect) { span in
            guard let start = storage.location(storage.documentRange.location, offsetBy: span.location),
                  let end = storage.location(start, offsetBy: span.length),
                  let target = NSTextRange(location: start, end: end)
            else { return }
            system.layoutManager.enumerateTextSegments(
                in: target, type: .selection, options: [.rangeNotRequired]
            ) { _, frame, _, _ in
                let rect = frame.offsetBy(dx: origin.x, dy: origin.y).intersection(dirtyRect)
                if !rect.isEmpty {
                    NSBezierPath(rect: rect).fill()
                }
                return true
            }
        }
    }

    /// Only ask TextKit for selection segments on damaged rows. A single
    /// paragraph can wrap onto thousands of lines, and the last paragraph
    /// need not fit the highlighter's separate viewport admission limit.
    func forEachMissingWord(
        _ selection: EditorSelectionSet, system: EditorTextSystem, in dirtyRect: NSRect,
        visit: (NSRange) -> Void
    ) {
        let origin = textContainerOrigin
        let rect = dirtyRect.intersection(visibleRect).offsetBy(dx: -origin.x, dy: -origin.y)
        let layout = system.layoutManager
        guard !rect.isEmpty, rect.maxY > 0,
              let first = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(0, rect.minY)))
        else { return }
        layout.enumerateTextLayoutFragments(from: first.rangeInElement.location, options: []) { fragment in
            let frame = fragment.layoutFragmentFrame
            guard frame.minY < rect.maxY else { return false }
            guard frame.maxY > rect.minY else { return true }
            let start = layout.offset(from: layout.documentRange.location, to: fragment.rangeInElement.location)
            let lines = fragment.textLineFragments
            let row = firstIndex(in: lines) { $0.typographicBounds.maxY > rect.minY - frame.minY }
            for line in lines[row...] {
                if line.typographicBounds.minY + frame.minY >= rect.maxY {
                    break
                }
                let local = line.characterRange
                let range = NSRange(location: start + local.location, length: local.length)
                let ranges = selection.ranges
                let lower = firstIndex(in: ranges) { $0.upperBound > range.location }
                for index in lower ..< ranges.count {
                    if ranges[index].location >= range.upperBound {
                        break
                    }
                    guard index != selection.primaryIndex, let span = ranges[index].intersection(range),
                          span.length > 0 else { continue }
                    visit(span)
                }
            }
            return true
        }
    }

    /// Both the rows and the disjoint selections are ordered by their end.
    private func firstIndex<T>(in values: [T], where reaches: (T) -> Bool) -> Int {
        var low = 0
        var high = values.count
        while low < high {
            let middle = low + (high - low) / 2
            if reaches(values[middle]) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}
