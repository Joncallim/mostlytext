import AppKit

extension EditorTextSystem {
    struct EmptyRow {
        let bounds: CGRect
        let baseline: CGFloat
    }

    /// TextKit may synthesize a final empty row inside the preceding
    /// paragraph. Only the actual final logical empty line owns that row.
    func trailingEmptyLine(in fragment: NSTextLayoutFragment, startingAt offset: Int) -> EmptyRow? {
        let length = lineIndex.utf16Length
        guard lineIndex.lineStartOffsets.last == length, (0 ... length).contains(offset),
              let row = fragment.textLineFragments.last, row.characterRange.length == 0,
              row.characterRange.location == length - offset else { return nil }
        let bounds = row.typographicBounds
        // During reflow the extra row can use the system font and start
        // inside the last real row. The editor uses the same base font
        // for both. Reuse the adjacent visual row only for this overlap.
        if let prior = fragment.textLineFragments.dropLast().last,
           prior.typographicBounds.maxY > bounds.minY + 0.5 {
            let extent = prior.typographicBounds
            let top = extent.maxY
            let corrected = CGRect(x: bounds.minX, y: top, width: bounds.width, height: extent.height)
            return EmptyRow(bounds: corrected, baseline: top + prior.glyphOrigin.y)
        }
        return EmptyRow(bounds: bounds, baseline: bounds.minY + row.glyphOrigin.y)
    }

    /// Account for the extra row only when the viewport already contains
    /// it. A distant caret must never cause layout here.
    var visibleTrailingHeight: CGFloat? {
        let length = lineIndex.utf16Length
        guard length > 0, lineIndex.lineStartOffsets.last == length, !lineIndexNeedsRebuild,
              length == textView.textStorage?.length,
              let viewport = layoutManager.textViewportLayoutController.viewportRange,
              viewport.endLocation.compare(contentStorage.documentRange.endLocation) == .orderedSame,
              let location = contentStorage.location(viewport.endLocation, offsetBy: -1),
              let fragment = layoutManager.textLayoutFragment(for: location), fragment.state == .layoutAvailable
        else { return nil }
        let start = contentStorage.offset(from: contentStorage.documentRange.location,
                                          to: fragment.rangeInElement.location)
        guard let row = trailingEmptyLine(in: fragment, startingAt: start),
              row.bounds.maxY > fragment.layoutFragmentFrame.height else { return nil }
        return fragment.layoutFragmentFrame.minY + row.bounds.maxY
    }
}
