import FileTree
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
    private let owner: ObjectIdentifier
    private let revision: Int
    private let collapsed: Set<String>

    init(_ controller: OutlineController) {
        owner = ObjectIdentifier(controller)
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
    func choose(_ page: Int, in controller: OutlineController, fileTree: FileTreeModel? = nil) {
        guard (0 ..< count).contains(page), page != index,
              ObjectIdentifier(controller) == owner, fileTree?.renamingURL == nil,
              controller.jsonRebuildCount == revision,
              controller.jsonCollapsedItemIDs == collapsed else { return }
        // Return must never open a previously selected file instead.
        fileTree?.selectedURL = nil
        controller.selectedItemID = nil
        controller.jsonSelectedItemID = visible[bounds(page).lowerBound].id
    }
}

struct JSONOutlineRangePicker: View {
    let page: JSONOutlinePage
    let controller: OutlineController
    var compact = false
    @Environment(\.locale) private var locale
    @Environment(FileTreeModel.self) private var fileTree: FileTreeModel?

    var body: some View {
        if page.count > 1 {
            Picker("Outline", selection: Binding(
                get: { page.index },
                set: { page.choose($0, in: controller, fileTree: fileTree) }
            )) {
                ForEach(0 ..< page.count, id: \.self) { index in
                    let range = page.bounds(index)
                    let numbers = IntegerFormatStyle<Int>.number.locale(locale)
                    let style = compact ? numbers.grouping(.never) : numbers
                    let first = (range.lowerBound + 1).formatted(style)
                    let last = range.upperBound.formatted(style)
                    Text(verbatim: "\(first)–\(last)").tag(index)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityIdentifier("jsonOutlineRange")
        }
    }
}
