import AppKit

// MARK: - Content (whole-document replacement)

public extension EditorTextSystem {
    /// Replaces the entire document text. This is intended for external reloads
    /// and conflict resolution; it resets selection and scroll.
    func setText(_ text: String) {
        cancelPendingExternalViewport()
        (textView as? EditorTextView)?.discardMarkedInsertion()
        textView.string = text
        // The undo history addresses ranges of the text just replaced; undoing into the new
        // text raised NSRangeException (a crash) once the string was shorter.
        history.resetForReplacement()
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
        // The editor is being installed with provisional dimensions.
        // Its attachment callback starts the bounded session correction.
        guard !isRestoringReadingPosition else { return }
        if deferPixelPositionUntilAttached() {
            return
        }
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
        // The accepted Preview line owns the next mount, even when the
        // hidden editor has never scrolled. Wait for the attached text
        // container's width before measuring the top of its paragraph.
        readingRequest = EditorReadingRequest()
        pendingScrollOffset = fallback
        pendingExternalViewport = EditorViewportSnapshot(
            selectedRange: selectedRange, scrollOffset: fallback,
            topVisibleUTF16Offset: utf16Offset, topVisibleFragmentOffset: 0
        )
        pendingExternalViewportRevision = editRevision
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
            selectedRange: selectionSet.primaryRange,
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
        let continuesReading = pendingReadingPosition == snapshot
        // A pending request tracks AppKit's first range for viewport
        // ownership. The one range that survives a reload is the primary.
        let selection = continuesReading ? selectionSet.primaryRange : snapshot.selectedRange
        cancelPendingExternalViewport()
        isPerformingProgrammaticTextUpdate = true
        defer { isPerformingProgrammaticTextUpdate = false }

        (textView as? EditorTextView)?.discardMarkedInsertion()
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
        textView.setSelectedRange(clampedToLiveText(selection))
        pendingScrollOffset = max(0, snapshot.scrollOffset)
        if continuesReading {
            // Another write may precede first layout. Keep a current
            // selection and fall back to pixels if the paragraph moved.
            let anchored = hasReadingAnchor(snapshot)
            pendingExternalViewport = EditorViewportSnapshot(
                selectedRange: selectedRange, scrollOffset: snapshot.scrollOffset,
                topVisibleUTF16Offset: anchored ? snapshot.topVisibleUTF16Offset : nil,
                topVisibleFragmentOffset: anchored ? snapshot.topVisibleFragmentOffset : nil
            )
            readingRequest = EditorReadingRequest()
        } else if let offset = snapshot.topVisibleUTF16Offset, offset < 0 || offset > lineIndex.utf16Length {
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
            history.resetForReplacement()
        }
        scheduleFrameHeightSync()
    }
}
