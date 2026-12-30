import FileCore
import Observation
import SwiftUI
import TextSearch

/// One submission path shared by the search field, result list, and the
/// panel's Return key handling. A List can take keyboard focus when its
/// filtered rows appear, so the field's onKeyPress alone is insufficient.
@MainActor
@Observable
final class QuickOpenSubmission {
    private let model: QuickOpenModel
    private let onOpen: @MainActor (QuickOpenModel.PresentedResult) async -> Bool
    private let onDismiss: () -> Void
    private(set) var isOpening = false

    init(
        model: QuickOpenModel,
        onOpen: @escaping @MainActor (QuickOpenModel.PresentedResult) async -> Bool,
        onDismiss: @escaping () -> Void
    ) {
        self.model = model
        self.onOpen = onOpen
        self.onDismiss = onDismiss
    }

    func indexDidRefresh() {
        model.refresh()
    }

    func panelWillClose() {
        model.close()
    }

    func submit(_ row: QuickOpenModel.PresentedResult) {
        guard !isOpening, model.select(row) else { return }
        submit()
    }

    func submit() {
        guard !isOpening, let selected = model.selectedResult else { return }
        isOpening = true
        Task { @MainActor in
            if await onOpen(selected) {
                onDismiss()
            } else {
                isOpening = false
                model.refresh()
            }
        }
    }
}

/// Quick Open's content (EPIC-22 §6.15, Slice 6b): a search field plus a
/// fuzzy-filtered file list, fully keyboard-operable — type to filter, arrow
/// keys to move the selection, Return to open, Escape to dismiss. Presented
/// in `QuickOpenPanel`. Structurally mirrors `CommandPaletteView` (same
/// field/list/keyboard shape); the two are not unified into one component
/// since Quick Open opens files while the palette invokes commands — issue
/// #117's own palette-consistency work stays scoped to Slice 9.
struct QuickOpenView: View {
    @Bindable var model: QuickOpenModel
    @Bindable var submission: QuickOpenSubmission
    let onDismiss: () -> Void

    @Environment(\.locale) private var locale
    @FocusState private var searchFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("Go to file…", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 18))
                .padding(12)
                .focused($searchFieldFocused)
                .accessibilityLabel("Quick Open search")
                .accessibilityIdentifier("quickOpenSearchField")
                // Keep the field editor and marked text alive while admission
                // suspends. An intervening edit revokes the submitted token.
                .modifier(PickerArrowKeys.files(model, locale))
                .onKeyPress(.return) {
                    submission.submit()
                    return .handled
                }
                .onKeyPress(.escape) {
                    onDismiss()
                    return .handled
                }

            Divider()

            if model.rows.isEmpty {
                Text(
                    model.isSearching ? "Searching…"
                        : model.isIndexUnavailable ? "Folder Unavailable" : "No Matching Files"
                )
                .foregroundStyle(.secondary)
                .padding()
                .accessibilityIdentifier("quickOpenEmptyState")
            } else {
                ScrollViewReader { proxy in
                    List(model.rows, id: \.path) { row in
                        QuickOpenRowView(path: row.path, isSelected: row == model.selectedResult)
                            .id(row.path)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                searchFieldFocused = true
                                submission.submit(row)
                            }
                    }
                    .disabled(submission.isOpening || model.isSearching)
                    .listStyle(.plain)
                    .frame(maxHeight: 280)
                    .onChange(of: PickerScrollPosition(
                        query: model.displayedEditGeneration,
                        index: model.selectedIndex
                    )) { _, position in
                        guard let index = position.index, let row = model.rows[safe: index] else { return }
                        proxy.scrollTo(row.path, anchor: index == 0 ? .top : nil)
                    }
                }
            }
        }
        // A short empty state can shrink the hosting panel permanently.
        // Keep its intended height while results leave and return.
        .frame(width: 480)
        .frame(minHeight: 360, alignment: .top)
        .background(.regularMaterial)
        .onAppear {
            model.refresh()
            searchFieldFocused = true
        }
    }
}

struct QuickOpenRowView: View {
    @Environment(\.locale) private var locale
    let path: IndexedPath
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // File/directory names, not user-facing UI strings — never
            // translated, matching `CommandPaletteRowView`'s own
            // `Text(verbatim:)` use for the same reason.
            Text(verbatim: path.basename)
            Text(verbatim: path.relativePath)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(isSelected ? Color.accentColor.opacity(0.2) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("quickOpenRow.\(path.relativePath)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(Self.accessibilityLabel(for: path, locale: locale))
    }

    static func accessibilityLabel(for path: IndexedPath, locale: Locale) -> String {
        if path.relativePath.utf8.elementsEqual(path.basename.utf8) {
            return path.basename
        }
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: .main)
        return String(localized: "\(path.basename), \(path.relativePath)", bundle: bundle, locale: locale)
    }
}
