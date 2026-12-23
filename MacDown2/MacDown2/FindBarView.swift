import EditorCore
import FileCore
import SwiftUI
import TextSearch

/// The tab owns Find state. This inline bar requests fresh matches and
/// asks the live editor to highlight, navigate or edit only current results.
struct FindBarView: View {
    @Environment(\.locale) private var locale
    @Bindable var model: EditorFindModel
    let recentQueries: [String]
    let onRememberQuery: (String) -> Void
    let onClearRecentQueries: () -> Void
    /// SwiftUI triggers a refresh. The actual request reads the live editor.
    let text: String
    let editor: () -> EditorTextSystem?
    /// Use the opening caret until the first search chooses a hit.
    let initialAnchor: Int
    /// A document edit refreshes highlights without selecting a hit under the caret.
    let onMatchesChanged: (_ reveal: Bool, _ navigationToken: UInt?) -> Void
    let onNavigationIntent: () -> UInt
    let onClose: () -> Void
    /// EPIC-22 §6.14, Slice 5b: called with the transaction Replace/Replace
    /// All built (`EditorFindModel.replaceCurrentTransaction(with:)`/
    /// `replaceAllTransaction(with:)`) so the caller can apply it to the
    /// live `EditorTextSystem` — this view never mutates text itself,
    /// matching `EditorFindModel`'s own "never mutates live text" contract.
    let onReplace: (EditorEditTransaction) -> Void
    /// EPIC-22 §6.14, Slice 5c: called with the `EditorSelectionSet` "Select
    /// All Matches" built, so the caller can install it on the live
    /// `EditorTextSystem`. This view never touches selection itself.
    let onSelectAll: (EditorSelectionSet) -> Void

    @FocusState var isQueryFocused: Bool
    @Environment(\.windowCoordinator) private var coordinator

    var body: some View {
        let copy = FindBarLocalizedCopy(locale: locale)
        VStack(spacing: 6) {
            FindBarLine {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Find", text: $model.query)
                        .textFieldStyle(.plain)
                        .focused($isQueryFocused)
                        .accessibilityIdentifier("findBarQueryField")
                        .onKeyPress(phases: .down) { press in
                            switch press.key {
                            case .return:
                                if press.modifiers.contains(.shift) {
                                    navigate(model.findPrevious)
                                } else {
                                    navigate(model.findNext)
                                }
                                return .handled
                            case .escape:
                                onClose()
                                return .handled
                            default:
                                return .ignored
                            }
                        }
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 4)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                .frame(minWidth: 0, maxWidth: .infinity)

                recentSearchMenu
                optionToggle("Aa", isOn: $model.options.isCaseSensitive,
                             help: copy.caseSensitive)
                optionToggle(
                    copy.wholeWordShort,
                    isOn: $model.options.isWholeWord,
                    help: copy.wholeWord
                )
                optionToggle(".*", isOn: $model.options.isRegex,
                             help: copy.regularExpression)
                optionToggle(
                    copy.inSelectionShort,
                    isOn: $model.options.searchesSelectionOnly,
                    help: copy.inSelection
                )

                if model.isSearching {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityIdentifier("findBarSearching")
                }

                if !model.isSearching {
                    statusLabel
                }

                Button {
                    navigate(model.findPrevious)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(model.isSearching || model.matchCount == 0)
                .help("Find Previous")
                .accessibilityIdentifier("findBarPreviousButton")

                Button {
                    navigate(model.findNext)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(model.isSearching || model.matchCount == 0)
                .help("Find Next")
                .accessibilityIdentifier("findBarNextButton")

                Button {
                    selectAllMatches()
                } label: {
                    Image(systemName: "selection.pin.in.out")
                }
                .disabled(model.isSearching || model.matchCount == 0)
                .help("Select All Matches")
                .accessibilityIdentifier("findBarSelectAllButton")

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                }
                .help("Close (Esc)")
                .accessibilityIdentifier("findBarCloseButton")
            }

            replaceRow
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("findBar")
        .onAppear {
            if model.pendingRevealNavigationToken != nil, editor()?.textView.hasMarkedText() == true {
                onClose()
                return
            }
            // Deferred one turn: set synchronously in `onAppear`, the focus
            // request never took effect (`isQueryFocused` never changed and
            // the editor stayed first responder), so typing after ⌃F went
            // into the document instead of the query.
            Task { @MainActor in
                await Task.yield()
                isQueryFocused = true
            }
            let navigationToken = model.pendingRevealNavigationToken
            model.pendingRevealNavigationToken = nil
            if navigationToken == nil {
                model.reconcileRemount(in: editor()?.text ?? text)
            }
            recomputeMatches(
                anchor: model.currentMatch?.range.location ?? model.dismissedAnchor ?? initialAnchor,
                sampleSelection: navigationToken != nil,
                reveal: navigationToken != nil,
                navigationToken: navigationToken
            )
        }
        // Opening the bar moves first responder into the query field on a
        // later SwiftUI pass, after the ⌃F key event already re-validated the
        // menus, so the Format menu kept offering Bold for the editor. Same
        // fix as `SidebarView`'s Focus Outline: re-validate once the focus
        // change has been applied (found by the first real run of
        // `EditingAssistsUITests`).
        .onChange(of: isQueryFocused) { _, _ in
            Task { @MainActor in
                await Task.yield()
                coordinator?.commandStateDidChange()
            }
        }
        // Literal search distinguishes canonically equal but byte-distinct
        // queries, so Swift's normal String equality is not a refresh trigger.
        .onChange(of: ExactTextFingerprint(model.query)) { _, _ in
            recomputeMatches(anchor: model.currentMatch?.range.location)
        }
        .onChange(of: model.options) { old, new in
            recomputeMatches(
                anchor: model.currentMatch?.range.location,
                sampleSelection: new.searchesSelectionOnly && !old.searchesSelectionOnly
            )
        }
        // Exact content identity, not `String` equality: a canonically-equal but byte-distinct change (U+00C5 → U+212B)
        // is a real edit that must refresh the matches.
        .onChange(of: ExactTextFingerprint(text)) { _, _ in
            refreshAfterTextChange()
        }
        .onDisappear {
            model.suspendView(in: editor()?.text ?? text)
            onRememberQuery(model.query)
        }
    }

    /// Always shown alongside the query row (not a collapsible "expand for
    /// replace" toggle — the simplest complete shape for this slice, and a
    /// standard one: e.g. Sublime Text's default Find bar does the same).
    private var replaceRow: some View {
        FindBarLine {
            HStack(spacing: 6) {
                Image(systemName: "arrow.turn.down.right")
                    .foregroundStyle(.secondary)
                TextField("Replace", text: $model.replacementText)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("findBarReplaceField")
                    .onKeyPress(phases: .down) { press in
                        switch press.key {
                        case .return:
                            replaceCurrent()
                            return .handled
                        case .escape:
                            onClose()
                            return .handled
                        default:
                            return .ignored
                        }
                    }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            .frame(minWidth: 0, maxWidth: .infinity)

            Button {
                replaceCurrent()
            } label: {
                ViewThatFits(in: .horizontal) {
                    Text("Replace").fixedSize()
                    Image(systemName: "arrow.turn.down.right")
                }
            }
            .accessibilityLabel("Replace")
            .help("Replace")
            .buttonStyle(.bordered)
            .disabled(model.currentMatch == nil || model.isSearching)
            .accessibilityIdentifier("findBarReplaceButton")

            Button {
                replaceAll()
            } label: {
                ViewThatFits(in: .horizontal) {
                    Text("Replace All").fixedSize()
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
            }
            .accessibilityLabel("Replace All")
            .help("Replace All")
            .buttonStyle(.bordered)
            .disabled(model.matchCount == 0 || model.isSearching)
            .accessibilityIdentifier("findBarReplaceAllButton")
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        if let error = model.error {
            Text(errorMessage(for: error, locale: locale))
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
                .accessibilityIdentifier("findBarError")
        } else if model.query.isEmpty {
            EmptyView()
        } else if model.matchCount == 0 {
            Text("No Results")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("findBarStatus")
        } else {
            Text(verbatim: String(
                localized: "\((model.currentIndex ?? 0) + 1) of \(model.matchCount)",
                bundle: ViewLocalizationBundle.resolve(locale: locale, in: .main),
                locale: locale
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("findBarStatus")
        }
    }
}

extension FindBarView {
    /// Runs `navigation` (`model.findNext`/`findPrevious`), then reports the
    /// resulting state up — used by both the keyboard (Return/Shift-Return)
    /// and the toolbar chevron buttons so both paths behave identically.
    func navigate(_ navigation: () -> SearchMatch?) {
        guard model.isActive, let system = editor(), system.canApplyCommandEdit,
              model.matchesAreCurrent(forLiveText: system.text) else { return }
        onRememberQuery(model.query)
        let navigationToken = onNavigationIntent()
        _ = navigation()
        onMatchesChanged(true, navigationToken)
    }

    func refreshAfterTextChange() {
        guard !model.hasCurrentOrPendingSearch(in: editor()?.text ?? text) else { return }
        recomputeMatches(anchor: model.currentMatch?.range.location, reveal: false)
    }

    /// Only the current request can refresh the editor. Reserve it before yielding.
    func recomputeMatches(
        anchor: Int?,
        sampleSelection: Bool = false,
        reveal: Bool = true,
        navigationToken: UInt? = nil
    ) {
        guard model.isActive else { return }
        let system = editor()
        guard system?.textView.hasMarkedText() != true else {
            if sampleSelection, model.options.searchesSelectionOnly {
                onClose()
            }
            return
        }
        let text = system?.text ?? text
        let target = reveal ? system.map(FindRevealTarget.init) : nil
        system?.setFindHighlights(matches: [], currentIndex: nil)
        // Sampled only when "In Selection" is being (re)established; every
        // other refresh uses the model's retained domain (#183 F03).
        let selection = sampleSelection ? system?.selectedRange : nil
        let intentToken = reveal ? (navigationToken ?? onNavigationIntent()) : nil
        let request = model.beginSearch(in: text, selection: selection, preferringLocationNear: anchor)
        let generation = model.searchGeneration
        Task {
            guard await request.value, model.isActive, model.searchGeneration == generation else { return }
            onMatchesChanged(target?.stillCurrent(in: editor()) == true, intentToken)
        }
    }
}

extension FindBarView {
    /// Return bypasses disabled buttons. Never build replacements while a
    /// search is in progress. The editor also checks the live text before applying.
    private func replaceCurrent() {
        guard !model.isSearching, let transaction = model.replaceCurrentTransaction(with: model.replacementText)
        else { return }
        onReplace(transaction)
    }

    /// See `replaceCurrent()`'s own doc comment — the same staleness risk
    /// applies here, at N matches instead of one.
    private func replaceAll() {
        guard !model.isSearching, let transaction = model.replaceAllTransaction(with: model.replacementText) else {
            return
        }
        onReplace(transaction)
    }

    /// A no-op while a search is still in flight, same staleness reasoning
    /// as `replaceCurrent()`/`replaceAll()` — installing a selection built
    /// from stale, pre-edit match positions would put the caret(s) at the
    /// wrong offsets. Closes the bar afterward, matching every comparable
    /// editor's own "Select All Matches hands off to ordinary multi-cursor
    /// editing" convention — the Find bar has done its job once the
    /// selection is installed.
    private func selectAllMatches() {
        guard model.isActive, let system = editor(), system.canApplyCommandEdit,
              model.matchesAreCurrent(forLiveText: system.text),
              let selection = model.selectionSetForAllMatches else { return }
        onSelectAll(selection)
        onClose()
    }
}

func errorMessage(for error: SearchQueryError, locale: Locale, bundle: Bundle = .main) -> String {
    let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
    return switch error {
    case let .invalidRegex(message): message
    // `EditorFindModel` never stores a cancelled search as its error; this
    // only keeps the switch exhaustive.
    case .cancelled: String(localized: "Search cancelled", bundle: bundle, locale: locale)
    case .timedOut: String(localized: "Search took too long — refine your query", bundle: bundle, locale: locale)
    }
}

/// A click in the editor does not have to mint a folder navigation token.
/// Allow a current result to refresh highlights without moving a newer caret.
@MainActor
struct FindRevealTarget {
    private weak var origin: EditorTextSystem?
    private let revision: UInt64
    private let selection: EditorSelectionSet

    init(_ system: EditorTextSystem) {
        origin = system
        revision = system.contentRevision
        selection = system.selectionSet
    }

    func stillCurrent(in system: EditorTextSystem?) -> Bool {
        guard let system, system === origin, system.canApplyCommandEdit else { return false }
        return system.contentRevision == revision && system.selectionSet == selection
    }
}
