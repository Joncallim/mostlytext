import EditorCore
import FileCore
import Highlighting
import Preview
import SwiftUI
import Themes

/// The editor pane and its status bar (epic-22-implementation.md §6.7, §17
/// Slice 2b). Split out of `DocumentEditorSplitView.swift` to stay under the
/// type-body-length/file-length lint budgets, matching
/// `DocumentEditorSplitView+Divider.swift`'s same reason — `editorConfiguration`,
/// `parseSession`, `appSettings`, and `reportedSelection` are internal (not
/// `private`) in the main file for that reason.
extension DocumentEditorSplitView {
    var statusBarSelection: NSRange {
        reportedSelection ?? editorStore.existingSystem(for: identity)?.selectionSet.primaryRange
            ?? NSRange(location: 0, length: 0)
    }

    /// Keep the fields in this document even at a 15% source split.
    /// The caller still removes the dock in Preview Only.
    @ViewBuilder
    func findDock(visible: Bool, height: CGFloat) -> some View {
        // EPIC-22 §6.14, Slice 5a: an inline docked bar, not a floating
        // panel — see `FindBarView`'s own doc comment. Reading the
        // model via `findStore.existingModel(for:)` rather than always
        // calling `findStore.model(for:)` means a tab that has never
        // had Find opened never allocates one, matching
        // `editorStore.existingSystem(for:)`'s own lazy convention used
        // just below for the status bar.
        if visible, let findModel = findStore.existingModel(for: identity), findModel.isActive {
            FindBarViewport(availableHeight: height) {
                FindBarView(
                    model: findModel,
                    recentQueries: findStore.recentQueries,
                    onRememberQuery: { findStore.rememberQuery($0) },
                    onClearRecentQueries: { findStore.clearRecentQueries() },
                    text: text,
                    editor: { editorStore.existingSystem(for: identity) },
                    initialAnchor: editorStore.existingSystem(for: identity)?.selectionSet.primaryRange.location ?? 0,
                    onMatchesChanged: { reveal, navigationToken in
                        applyFindHighlights(findModel, reveal: reveal, navigationToken: navigationToken)
                    },
                    onNavigationIntent: { coordinator?.folderSearchNavigationDidChange() ?? 0 },
                    onClose: { closeFindBar(findModel) },
                    onReplace: { applyFindReplacement($0, model: findModel) },
                    onSelectAll: { applySelectAllMatches($0) }
                )
                // The "In Selection" domain follows every edit while Find is open.
                .onAppear {
                    let system = editorStore.existingSystem(for: identity)
                    // Keep tracking unscoped reloads in Preview Only. The model and
                    // editor are tab-owned, and neither is retained by this observer.
                    system?.textChangeObserver = { [weak findModel, weak system] change in
                        guard let findModel, findModel.isActive, let system else { return }
                        findModel.noteTextChange(change)
                        if system.canApplyCommandEdit,
                           findModel.canRetainHighlights(after: change, in: system.liveTextSource) {
                            system.setFindHighlights(matches: findModel.matches, currentIndex: findModel.currentIndex)
                        } else {
                            system.setFindHighlights(matches: [], currentIndex: nil)
                        }
                    }
                }
            }
        }
    }

    var editorPane: some View {
        VStack(spacing: 0) {
            EditorView(
                text: $text,
                identity: identity,
                configuration: editorConfiguration,
                store: editorStore,
                onSelectionChange: { range in
                    reportedSelection = range
                    outlineController.referenceOffsetDidChange(range.location)
                    outlineController.jsonReferenceOffsetDidChange(range.location)
                },
                onScrollChange: { offset in
                    handleEditorScroll(utf16Offset: offset)
                    outlineController.jsonReferenceOffsetDidChange(offset)
                },
                onLayoutChange: {
                    if let editor = editorStore.existingSystem(for: identity),
                       let window = editor.textView.window as? DocumentWindow {
                        window.finishNewDocumentFocus(editor: editor)
                    }
                    coordinator?.folderSearchEditorLayoutChanged(tabID: identity)
                    coordinator?.finishMathSourceNavigation(in: model, identity: identity, session: mathSession)
                    alignRestoredPreview()
                }
            )
            .accessibilityIdentifier("editorPane")
            .overlay(alignment: .bottomTrailing) {
                // With the status bar hidden, the reduced-highlighting note
                // still needs a non-modal home (register row H5).
                if appSettings?.editor.showsStatusBar == false,
                   let note = ReducedHighlightingNote(highlightStore.state(for: identity)) {
                    ReducedHighlightingNoteView(note: note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                        .padding(8)
                }
            }
            .task(id: identity) {
                // Reuse the primary of the mounted system, including on a
                // return from Preview Only where the tab survived the pane.
                let editor = editorStore.existingSystem(for: identity)
                let bundle = ViewLocalizationBundle.resolve(locale: locale, in: .main)
                editor?.textView.setAccessibilityLabel(String(localized: "Editor", bundle: bundle, locale: locale))
                reportedSelection = editor?.selectionSet.primaryRange
                attachHighlighter()
                coordinator?.commandStateDidChange()
            }

            // `system.text`/`system.lineIndex` are read together from the SAME
            // live `EditorTextSystem`, not from the `text` SwiftUI binding:
            // the binding is only as current as the last SwiftUI render pass,
            // while `system.lineIndex` reflects the text system's real,
            // synchronous state. Mixing the two crashed
            // `EditorLineIndex.column(atUTF16Offset:onLine:in:)` with an
            // out-of-bounds substring range the moment a filter or other
            // programmatic edit changed the text system faster than SwiftUI
            // re-rendered `text` (found by `TextFilterCoordinatorTests`'
            // real, mounted-window integration test).
            if appSettings?.editor.showsStatusBar != false,
               let system = editorStore.existingSystem(for: identity),
               let encodingOrigin = DocumentActionAuthority(model: model),
               encodingOrigin.identity.tabID == tab.id,
               encodingOrigin.identity.documentID == document.id,
               encodingOrigin.identity.recoveryEpoch == document.recoveryEpoch {
                EditorStatusBarMetricsObserver(
                    store: system.documentMetricsStore,
                    revision: system.contentRevision
                ) { metrics in
                    EditorStatusBarView(
                        source: system.liveTextSource,
                        metrics: metrics,
                        selectedRange: statusBarSelection,
                        lineIndex: system.lineIndex,
                        indentationWidth: appSettings?.editor.indentationWidth ?? 4,
                        convertsTabsToSpaces: appSettings?.editor.convertsTabsToSpaces ?? true,
                        onGoToLine: { coordinator?.toggleGoToLine() },
                        encoding: EncodingStatusItem(
                            metadata: document.encoding,
                            isChangeable: document.hasEncodableBackingFile,
                            onReopen: {
                                coordinator?.reopenDocument(in: model, withEncoding: $0, origin: encodingOrigin)
                            },
                            onSave: { coordinator?.saveDocument(in: model, withEncoding: $0, origin: encodingOrigin) }
                        ),
                        lineEnding: metrics.map { current in
                            LineEndingStatusItem(
                                profile: current.lineEndings,
                                onConvert: { [weak system] in
                                    guard let system, system.convertLineEndings(to: $0) else { return }
                                    system.textView.window?.makeFirstResponder(system.textView)
                                }
                            )
                        },
                        syntaxMode: syntaxModeItem,
                        reducedHighlighting: ReducedHighlightingNote(highlightStore.state(for: identity)),
                        palette: ResolvedPresentationPalette(theme: themeController.current)
                    )
                }
                .task(id: system.contentRevision) {
                    system.requestDocumentMetrics()
                }
            }
        }
    }

    /// Forwards the editor's visible top line into the scroll-sync
    /// controller so the preview follows. `utf16Offset` comes from
    /// `EditorView`'s scroll callback (see `EditorTextSystem.topVisibleUTF16Offset`).
    ///
    /// Skips the outline update while `scrollController.isJumping`: an
    /// animated `revealSelection` (the outline's own jump) fires this
    /// callback once per frame of its ~0.2s scroll animation, and those
    /// mid-flight offsets don't yet reflect the jump's target — reading them
    /// back into the outline overwrote the correct highlight (already set
    /// synchronously by the jump's own selection change, below in
    /// `pendingJumpLineRange`) with a stale one, leaving the *previous*
    /// heading bolded after a jump landed correctly.
    func handleEditorScroll(utf16Offset: Int) {
        guard PreviewRouter.previewKind(for: document.format) == .markdown,
              let editor = editorStore.existingSystem(for: identity),
              editor.canApplyCommandEdit, !editor.isRestoringReadingPosition, editor.textView.window != nil,
              let length = editor.textView.textStorage?.length, editor.lineIndex.utf16Length == length,
              (0 ... length).contains(utf16Offset) else { return }
        // A missing fragment during attachment also reports zero.
        guard utf16Offset > 0 || editor.viewportSnapshot().topVisibleUTF16Offset == 0 else { return }
        // The visible paragraph belongs to the live storage. Mapping it
        // through the last parse would clamp a large paste to the old EOF.
        // Even a replacement of identical length can move the line breaks.
        let line = editor.lineIndex.line(atUTF16Offset: utf16Offset)
        if markdownPreviewNavigation?.editorFollowingPreview !== editor, markdownPreviewNavigation?.keepsJumpAtBottom(
            topLine: line, editor: editor, model: model, scroll: scrollController
        ) != true {
            if let parsed = parseSession.document?.sourceMap, parsed.utf16Length == length,
               parsed.line(atUTF16Offset: utf16Offset) == line, !scrollController.map.entries.isEmpty {
                scrollController.editorDidScroll(toLine: line)
            } else {
                scrollController.retainEditorLineForNextLayout(line)
            }
        }
        guard !scrollController.isJumping else { return }
        outlineController.referenceOffsetDidChange(utf16Offset)
    }

    var syntaxModeItem: SyntaxModeStatusItem {
        SyntaxModeStatusItem(autoFormat: document.format, syntaxFormat: tab.syntaxFormat, locale: locale) { formatID in
            model.tabStore.setSyntaxMode(formatID, for: tab.id)
            coordinator?.scheduleSaveSession()
            if let system = editorStore.existingSystem(for: identity) {
                system.textView.window?.makeFirstResponder(system.textView)
            }
        }
    }

    func attachHighlighter() {
        guard let textSystem = editorStore.existingSystem(for: identity) else { return }
        _ = highlightStore.highlighter(
            for: identity,
            textSystem: textSystem,
            languageID: tab.syntaxFormat.highlightLanguageID,
            theme: themeController.current
        )
    }

    /// Pushes `model`'s current match list/index to the text view for
    /// highlighting, and reveals (selects + scrolls to) the current match —
    /// called by `FindBarView` after every query/option/text change and
    /// every Find Next/Previous, so the visible highlight and the live
    /// selection never lag behind the model by more than one SwiftUI update.
    func applyFindHighlights(
        _ model: EditorFindModel,
        reveal: Bool = true,
        navigationToken: UInt? = nil,
        navigationCoordinator: WindowCoordinator? = nil
    ) {
        // An edit or IME update can precede SwiftUI's next search, even at equal length.
        guard model.isActive, let system = editorStore.existingSystem(for: identity),
              system.canApplyCommandEdit, model.matchesAreCurrent(forLiveText: system.text)
        else { return }
        system.setFindHighlights(matches: model.matches, currentIndex: model.currentIndex)
        if reveal,
           let navigationToken,
           (navigationCoordinator ?? coordinator)?.folderSearchNavigationIsCurrent(navigationToken) == true,
           let current = model.currentMatch {
            system.revealSelection(utf16Range: current.range, flash: false, animated: true)
        }
    }

    /// Preserve the query and anchor, then release the old hit list.
    func closeFindBar(_ model: EditorFindModel) {
        let system = editorStore.existingSystem(for: identity)
        if let system {
            FindQueryInput.returnFocus(for: model, to: system)
        }
        model.isActive = false
        system?.setFindHighlights(ranges: [], currentIndex: nil)
    }

    /// Applies a Replace/Replace All transaction `FindBarView` built
    /// (EPIC-22 §6.14, Slice 5b) to the live text system — this is the only
    /// thing that actually mutates the document; `EditorFindModel` itself
    /// never does (see that type's own doc comment). Re-runs the search
    /// against the POST-edit text afterward, anchored at the transaction's
    /// own `resultingSelection` (already computed as "right after the
    /// last thing this transaction replaced"), since every match after
    /// what was just replaced has shifted and the replacement text itself
    /// may have changed which text still matches at all.
    func applyFindReplacement(_ transaction: EditorEditTransaction, model: EditorFindModel) {
        guard model.isActive, let system = editorStore.existingSystem(for: identity),
              system.canApplyCommandEdit, !model.isSearching else { return }
        // Refuse stale offsets and refresh only from committed text. A marked
        // or detached editor never contributes a provisional search snapshot.
        let current = model.matchesAreCurrent(forLiveText: system.text)
        if current {
            system.apply(transaction)
        }
        let anchor = current ? transaction.resultingSelection?.primaryRange.location : nil
        let navigationToken = current ? coordinator?.folderSearchNavigationDidChange() : nil
        let target = FindRevealTarget(system)
        system.setFindHighlights(matches: [], currentIndex: nil)
        let request = model.beginSearch(in: system.text, preferringLocationNear: anchor)
        let generation = model.searchGeneration
        Task {
            guard await request.value, model.isActive, generation == model.searchGeneration else { return }
            let reveal = current && target.stillCurrent(in: editorStore.existingSystem(for: identity))
            applyFindHighlights(model, reveal: reveal, navigationToken: navigationToken)
        }
    }

    /// Installs "Select All Matches" (EPIC-22 §6.14, Slice 5c) on the live
    /// text system. Deliberately does NOT call `revealSelection(utf16Range:)`
    /// afterward — that method collapses to a SINGLE range internally
    /// (`textView.setSelectedRange`), which would destroy the multi-selection
    /// this just installed. `scrollToVisible(utf16Range:)` only scrolls, so
    /// the primary match comes into view without touching selection at all.
    func applySelectAllMatches(
        _ selection: EditorSelectionSet,
        navigationCoordinator: WindowCoordinator? = nil
    ) {
        guard let system = editorStore.existingSystem(for: identity), system.canApplyCommandEdit else { return }
        // Installing a multi-selection is itself a user-driven navigation
        // intent. Invalidate any folder-search open that is still suspended
        // on file/root work before it can resume and collapse this selection.
        (navigationCoordinator ?? coordinator)?.folderSearchNavigationDidChange()
        system.selectionSet = selection
        system.scrollToVisible(utf16Range: selection.primaryRange)
    }
}
