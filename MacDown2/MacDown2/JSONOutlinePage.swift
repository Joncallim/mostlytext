import JSONSupport
import OutlineUI
import SwiftUI

/// Keep the entire analysis for search and navigation. Only one range
/// participates in each native table's row registration and diff.
@MainActor
struct JSONOutlinePage {
    static let size = 256
    let index: Int
    private let visible: [JSONOutlineRow]
    private let revision: Int
    private let collapsed: Set<String>

    init(_ controller: OutlineController) {
        revision = controller.jsonRebuildCount
        collapsed = controller.jsonCollapsedItemIDs
        let rows = JSONOutlineBuilder.visibleRows(controller.jsonItems, collapsed: collapsed)
        visible = rows
        func position(of id: String?) -> Int? {
            guard let id else { return nil }
            return rows.firstIndex { $0.id == id }
        }
        let anchor = position(of: controller.jsonSelectedItemID) ?? position(of: controller.jsonCurrentItemID)
        index = (anchor ?? 0) / Self.size
    }

    var count: Int {
        (visible.count + Self.size - 1) / Self.size
    }

    var rows: ArraySlice<JSONOutlineRow> {
        visible[bounds(index)]
    }

    func bounds(_ page: Int) -> Range<Int> {
        let start = page * Self.size
        return start ..< min(start + Self.size, visible.count)
    }

    /// Selecting a range highlights its first row in the list. Only the
    /// existing title and Return actions can move the editor's selection.
    func choose(_ page: Int, in controller: OutlineController) {
        guard (0 ..< count).contains(page), page != index,
              controller.jsonRebuildCount == revision,
              controller.jsonCollapsedItemIDs == collapsed else { return }
        controller.jsonSelectedItemID = visible[bounds(page).lowerBound].id
    }
}

struct JSONOutlineRangePicker: View {
    let page: JSONOutlinePage
    let controller: OutlineController
    @Environment(\.locale) private var locale

    var body: some View {
        if page.count > 1 {
            Picker("Outline", selection: Binding(
                get: { page.index },
                set: { page.choose($0, in: controller) }
            )) {
                ForEach(0 ..< page.count, id: \.self) { index in
                    let range = page.bounds(index)
                    let first = (range.lowerBound + 1).formatted(.number.locale(locale))
                    let last = range.upperBound.formatted(.number.locale(locale))
                    Text(verbatim: "\(first)–\(last)").tag(index)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityIdentifier("jsonOutlineRange")
        }
    }
}
