import FileCore
import OutlineUI
import SwiftUI
import Workspace

/// Page the full tree because updating 12,481 native rows at once stalled the editor.
struct MarkdownOutlineRows: View {
    let controller: OutlineController
    @Environment(\.locale) private var locale
    @State private var requestedPage: Int?

    static let pageSize = 256

    var body: some View {
        let rows = OutlineTree.visibleRows(controller.items, collapsed: controller.collapsedItemIDs)
        let pageCount = max(1, (rows.count + Self.pageSize - 1) / Self.pageSize)
        let selectedPage = pageContaining(controller.selectedItemID, in: rows)
        let page = min(
            selectedPage ?? requestedPage ?? pageContaining(controller.currentItemID, in: rows) ?? 0,
            pageCount - 1
        )
        if pageCount > 1 {
            Picker("Heading range", selection: Binding(get: { page }, set: { choosePage($0, in: rows) })) {
                ForEach(0 ..< pageCount, id: \.self) { page in
                    let range = Self.bounds(page: page, count: rows.count)
                    let first = (range.lowerBound + 1).formatted(.number.locale(locale))
                    let last = range.upperBound.formatted(.number.locale(locale))
                    Text(verbatim: "\(first)–\(last)").tag(page)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("outlineRange")
        }
        ForEach(rows[Self.bounds(page: page, count: rows.count)]) { row in
            OutlineRowView(item: row.item, depth: row.depth, outlineController: controller)
                .listRowInsets(.vertical, 0)
                .id(SidebarSelection.outline(row.item.id))
                .tag(SidebarSelection.outline(row.item.id))
                .accessibilityIdentifier("outlineRow-\(row.item.id)")
        }
    }

    private static func bounds(page: Int, count: Int) -> Range<Int> {
        let first = page * pageSize
        return first ..< min(first + pageSize, count)
    }

    private func pageContaining(_ headingID: Int?, in rows: [OutlineRow]) -> Int? {
        guard let headingID, let index = rows.firstIndex(where: { $0.id == headingID }) else { return nil }
        return index / Self.pageSize
    }

    private func choosePage(_ page: Int, in rows: [OutlineRow]) {
        requestedPage = page
        let visibleRows = rows[Self.bounds(page: page, count: rows.count)]
        if let selected = controller.selectedItemID, !visibleRows.contains(where: { $0.id == selected }) {
            controller.selectedItemID = nil
        }
    }
}

/// Fill the row with separate targets so tapping the disclosure never activates the title.
struct OutlineRowLabel: View {
    let title: String
    let depth: Int
    let hasChildren: Bool
    let collapsed: Bool
    let current: Bool
    let toggle: () -> Void
    let activate: () -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        let minimumHeight: CGFloat = 32
        let indent = CGFloat(depth) * 14
        ZStack(alignment: .leading) {
            Text(verbatim: OutlineRowView.displayTitle(title, locale: locale))
                .fontWeight(current ? .semibold : .regular)
                .foregroundStyle(
                    title.isEmpty ? AnyShapeStyle(.tertiary) :
                        (current ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                )
                .lineLimit(1)
                .padding(.leading, indent + 16)
                .frame(maxWidth: .infinity, minHeight: minimumHeight, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { activate() })
            if hasChildren {
                Button(action: toggle) {
                    Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 12, height: 12)
                        .frame(minHeight: minimumHeight, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(collapsed ? Text("Expand") : Text("Collapse"))
                .padding(.leading, indent)
                .accessibilitySortPriority(1)
            }
        }
    }
}

struct OutlineRowView: View {
    let item: OutlineItem
    let depth: Int
    @Bindable var outlineController: OutlineController

    var body: some View {
        let revision = outlineController.markdownRebuildCount
        OutlineRowLabel(
            title: item.title, depth: depth, hasChildren: !item.children.isEmpty,
            collapsed: isCollapsed, current: isCurrent,
            toggle: {
                guard outlineController.markdownRebuildCount == revision else { return }
                toggleCollapsed()
            },
            activate: { outlineController.activate(item.id, from: revision) }
        )
    }

    private var isCollapsed: Bool {
        outlineController.collapsedItemIDs.contains(item.id)
    }

    private var isCurrent: Bool {
        outlineController.currentItemID == item.id
    }

    private func toggleCollapsed() {
        if isCollapsed {
            outlineController.collapsedItemIDs.remove(item.id)
        } else {
            // A collapsed descendant cannot remain the target of Return.
            if let target = outlineController.selectedItemID ?? outlineController.currentItemID,
               OutlineTree.item(withID: target, in: item.children) != nil {
                outlineController.selectedItemID = item.id
            }
            outlineController.collapsedItemIDs.insert(item.id)
        }
    }

    static func displayTitle(_ title: String, locale: Locale, bundle: Bundle = .main) -> String {
        guard title.isEmpty else { return title }
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return String(localized: "Untitled section", bundle: bundle, locale: locale)
    }
}

extension SidebarSection {
    func title(locale: Locale, bundle: Bundle = .main) -> String {
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return switch self {
        case .folder: String(localized: "Folder", bundle: bundle, locale: locale)
        case .outline: String(localized: "Outline", bundle: bundle, locale: locale)
        case .search: String(localized: "Search", bundle: bundle, locale: locale)
        }
    }

    var systemImage: String {
        switch self {
        case .folder: "folder"
        case .outline: "list.bullet"
        case .search: "magnifyingglass"
        }
    }
}
