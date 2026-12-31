import AppKit

extension EditorPresentedLines {
    struct EmptyRow {
        let bounds: CGRect
        let baseline: CGFloat
    }

    /// TextKit may synthesize a final empty row inside the preceding
    /// paragraph. Only the actual final logical empty line owns that row.
    @MainActor
    func trailingEmptyLine(in fragment: NSTextLayoutFragment, startingAt offset: Int) -> EmptyRow? {
        let length = utf16Length
        guard (0 ... length).contains(offset), numberStarting(at: length) != nil,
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
}

extension EditorTextSystem {
    /// The last-row lookup can itself resize the view. These bounds need
    /// no new layout and apply during nested calls as well.
    func insertionFloor(for view: EditorTextView, proposed: NSSize) -> CGFloat {
        let attachment = scrollView as? EditorAttachmentScrollView
        return max(
            redrawScrollerFloor, savedColumnFloor(for: proposed),
            attachment?.minimumVisibleEnd(for: view, owner: self) ?? 0,
            attachment?.minimumRevealedEnd(for: view, owner: self, height: proposed.height) ?? 0
        )
    }

    /// Editing and configuration changes invalidate the last measurement.
    /// The size comes from the current fragment, never a saved height.
    var visibleEmptyRowExtent: CGFloat? {
        guard let signature = lastFrameSyncSignature, signature.editRevision == editRevision,
              signature.width == textView.frame.width, signature.textLength == lineIndex.utf16Length,
              !textView.hasMarkedText(), let bottom = trailingRowBottom(onlyOverflow: false),
              lastFrameSyncSignature == signature, signature.editRevision == editRevision
        else { return nil }
        let extent = bottom + textView.textContainerInset.height * 2
        return extent.isFinite ? extent : nil
    }

    /// Account for the extra row only when the viewport already contains
    /// it. A distant caret must never cause layout here.
    var visibleTrailingHeight: CGFloat? {
        trailingRowBottom(onlyOverflow: true)
    }

    /// Frame sync needs only a correction. During a proposed shrink the
    /// native fragment can still be full size until AppKit applies it.
    private func trailingRowBottom(onlyOverflow: Bool) -> CGFloat? {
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
        guard let row = EditorPresentedLines(lineIndex).trailingEmptyLine(in: fragment, startingAt: start),
              !onlyOverflow || row.bounds.maxY > fragment.layoutFragmentFrame.height else { return nil }
        return fragment.layoutFragmentFrame.minY + row.bounds.maxY
    }
}
