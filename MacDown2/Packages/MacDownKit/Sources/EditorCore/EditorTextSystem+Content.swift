import AppKit

// MARK: - Content (whole-document replacement)

public extension EditorTextSystem {
    /// Replaces the entire document text. This is intended for external reloads
    /// and conflict resolution; it resets selection and scroll.
    func setText(_ text: String) {
        cancelPendingExternalViewport()
        textView.string = text
        // The undo history addresses ranges of the text just replaced; undoing into the new
        // text raised NSRangeException (a crash) once the string was shorter.
        undoManager.removeAllActions()
        editRevision &+= 1
        lineIndex.rebuild(text: text as NSString)
        textChangeObserver?(.untracked)
        // A wholesale text replacement invalidates any measured height from
        // the previous document — see `syncFrameHeightToContent`. It also
        // invalidates any cached multi-selection state (§6.10, Slice 3b-i):
        // a stale `storedSelectionSet` referencing offsets from the
        // PREVIOUS document could otherwise be wrongly resurrected by
        // `selectionSet`'s getter if the new document's own caret happens
        // to coincide with the old cached primary (e.g. both `(0, 0)`) —
        // found by an independent hostile review of PR #129.
        measuredContentHeight = 0
        lastFrameSyncSignature = nil
        storedSelectionSet = nil
        // TextKit can restore the previous document's frame after an immediate
        // measurement while its replacement layout is still settling. The
        // deferred sync also covers callers outside EditorView.updateNSView.
        scheduleFrameHeightSync()
    }

    /// Prefer a source anchor over the last raw offset on a new mount.
    /// Let the normal frame pass settle after the actual width is known.
    internal func restoreViewportOnMount() {
        if applyPendingExternalViewport() {
            scheduleFrameHeightSync()
        } else {
            applyPendingScrollOffset()
        }
    }

    /// Preview can be the only mounted pane. Keep its latest accepted line
    /// for this text revision without making a selection or laying out an
    /// invisible editor. A delayed parse may still describe another revision.
    func rememberPreviewPosition(line: Int, utf16Offset: Int, sourceLength: Int) {
        guard scrollView == nil, !lineIndexNeedsRebuild,
              sourceLength == lineIndex.utf16Length,
              line > 0, line <= lineIndex.lineCount,
              lineIndex.lineStartOffsets[line - 1] == utf16Offset
        else { return }
        let fallback = scrollOffset
        cancelPendingExternalViewport()
        pendingScrollOffset = fallback
        pendingExternalViewport = EditorViewportSnapshot(
            selectedRange: selectedRange, scrollOffset: fallback,
            topVisibleUTF16Offset: utf16Offset
        )
        pendingExternalViewportRevision = editRevision
    }

    /// The last position accepted for this revision, even before the
    /// editor has a width. Never snapshot a fallback pixel as a paragraph.
    var hiddenPreviewSourceOffset: Int? {
        guard scrollView == nil, pendingExternalViewportRevision == editRevision,
              let offset = pendingExternalViewport?.topVisibleUTF16Offset,
              isCurrentLineStart(offset) else { return nil }
        return offset
    }

    /// Restore through the same pending anchor as a live Preview scroll.
    /// Keep the pixel fallback for an absent or shortened paragraph.
    func restoreHiddenPreviewSourceOffset(_ offset: Int) {
        guard isCurrentLineStart(offset) else { return }
        rememberPreviewPosition(
            line: lineIndex.line(atUTF16Offset: offset), utf16Offset: offset, sourceLength: lineIndex.utf16Length
        )
    }

    private func isCurrentLineStart(_ offset: Int) -> Bool {
        guard !lineIndexNeedsRebuild, !textView.hasMarkedText(),
              offset >= 0, offset <= lineIndex.utf16Length else { return false }
        let line = lineIndex.line(atUTF16Offset: offset)
        return lineIndex.lineStartOffsets[line - 1] == offset
    }

    /// Captures the selection and vertical viewport before an external reload.
    func viewportSnapshot() -> EditorViewportSnapshot {
        let sourceLocation: Int?
        let fragmentOffset: CGFloat?
        if let scrollView,
           let fragment = layoutManager.textLayoutFragment(for: textView.convert(
               scrollView.contentView.bounds.origin,
               from: scrollView.contentView
           )) {
            sourceLocation = contentStorage.offset(
                from: contentStorage.documentRange.location,
                to: fragment.rangeInElement.location
            )
            fragmentOffset = scrollOffset - fragment.layoutFragmentFrame.minY - textView.textContainerInset.height
        } else if scrollView == nil, pendingExternalViewportRevision == editRevision,
                  let anchor = pendingExternalViewport?.topVisibleUTF16Offset,
                  anchor >= 0, anchor <= lineIndex.utf16Length {
            // A clean reload while reading Preview must carry the most
            // recent accepted source anchor through the replacement.
            sourceLocation = anchor
            fragmentOffset = pendingExternalViewport?.topVisibleFragmentOffset
        } else {
            // An unavailable fragment is not a source anchor at zero. Keep
            // the raw-offset fallback for editors without visible layout.
            sourceLocation = nil
            fragmentOffset = nil
        }
        return EditorViewportSnapshot(
            selectedRange: selectedRange,
            scrollOffset: scrollOffset,
            topVisibleUTF16Offset: sourceLocation,
            topVisibleFragmentOffset: fragmentOffset
        )
    }

    /// Replaces editor content from a stable external snapshot without
    /// creating a user edit or losing the visible location where possible.
    func replaceTextFromExternal(
        _ text: String,
        preserving snapshot: EditorViewportSnapshot,
        clearUndo: Bool
    ) {
        cancelPendingExternalViewport()
        isPerformingProgrammaticTextUpdate = true
        defer { isPerformingProgrammaticTextUpdate = false }

        textView.string = text
        lastExternalReplacementText = text
        editRevision &+= 1
        lineIndex.rebuild(text: text as NSString)
        textChangeObserver?(.untracked)
        measuredContentHeight = 0
        lastFrameSyncSignature = nil
        // See `setText`'s identical reset for why: a stale multi-selection
        // cache must never survive a whole-document replacement.
        storedSelectionSet = nil
        textView.setSelectedRange(clampedToLiveText(snapshot.selectedRange))
        pendingScrollOffset = max(0, snapshot.scrollOffset)
        if let offset = snapshot.topVisibleUTF16Offset, offset < 0 || offset > lineIndex.utf16Length {
            // The reader's paragraph was removed. Drop its location, but
            // keep the raw fallback owned by this reload so new input or
            // a revision change can still cancel it before layout.
            pendingExternalViewport = EditorViewportSnapshot(
                selectedRange: snapshot.selectedRange, scrollOffset: snapshot.scrollOffset
            )
        } else {
            pendingExternalViewport = snapshot
        }
        pendingExternalViewportRevision = editRevision
        if clearUndo {
            undoManager.removeAllActions()
        }
        scheduleFrameHeightSync()
    }
}
