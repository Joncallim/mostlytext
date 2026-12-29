import Accessibility
import SwiftUI

/// A wheel scroll can move the keyboard choice offscreen. Publishing a different
/// filter must reveal that choice even when the numeric index stays the same.
/// Only observe a completed filter so a pending lookup cannot target stale rows.
struct PickerScrollPosition<Query: Equatable>: Equatable {
    let query: Query
    let index: Int?
}

/// Arrow navigation keeps the search field focused. VoiceOver therefore
/// needs the result's label at the time of the key press, even when a
/// single match wraps to itself. Filtering and list clicks have their
/// own feedback and must not queue announcements for earlier results.
@MainActor
enum PickerArrowKeys: ViewModifier {
    case commands(CommandPaletteModel, Locale)
    case files(QuickOpenModel, Locale)
    case snippets(SnippetPickerModel)

    func body(content: Content) -> some View {
        content
            .onKeyPress(.downArrow) {
                move(by: 1)
                return .handled
            }
            .onKeyPress(.upArrow) {
                move(by: -1)
                return .handled
            }
    }

    func move(by delta: Int, announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }) {
        switch self {
        case let .commands(model, locale):
            model.moveSelection(by: delta)
            guard let row = model.rows[safe: model.selectedIndex] else { return }
            announce(CommandPaletteRowView.accessibilityLabel(for: row, locale: locale))
        case let .files(model, locale):
            model.moveSelection(by: delta)
            // Older rows may still be visible during a new query.
            guard let row = model.selectedResult else { return }
            announce(QuickOpenRowView.accessibilityLabel(for: row.path, locale: locale))
        case let .snippets(model):
            model.moveSelection(by: delta)
            guard let snippet = model.selectedSnippet else { return }
            announce(snippet.name)
        }
    }
}
