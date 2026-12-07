import FileCore
import OutlineUI
import SwiftUI
import Workspace

/// The outline tree retains every heading. Only the chosen range enters
/// SwiftUI's native table, whose row updates stalled with 12,481 children.
struct MarkdownOutlineRows: View {
    let controller: OutlineController
    @Environment(\.locale) private var locale
    @State private var requestedPage = 0

    static let pageSize = 256

    var body: some View {
        let rows = OutlineTree.visibleRows(controller.items, collapsed: controller.collapsedItemIDs)
        let pageCount = max(1, (rows.count + Self.pageSize - 1) / Self.pageSize)
        let page = min(requestedPage, pageCount - 1)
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
            .onAppear { revealSelection(in: rows) }
            .onChange(of: pageCount) { _, count in
                requestedPage = min(requestedPage, count - 1)
                revealSelection(in: rows)
            }
            .onChange(of: controller.selectedItemID) { _, _ in revealSelection(in: rows) }
            .onChange(of: controller.focusRequestID) { _, _ in revealSelection(in: rows) }
        }
        ForEach(rows[Self.bounds(page: page, count: rows.count)]) { row in
            OutlineRowView(item: row.item, depth: row.depth, outlineController: controller)
                .tag(SidebarSelection.outline(row.item.id))
                .accessibilityIdentifier("outlineRow-\(row.item.id)")
        }
    }

    private static func bounds(page: Int, count: Int) -> Range<Int> {
        let first = page * pageSize
        return first ..< min(first + pageSize, count)
    }

    private func revealSelection(in rows: [OutlineRow]) {
        guard let index = rows.firstIndex(where: { $0.id == controller.selectedItemID }) else { return }
        let page = index / Self.pageSize
        if requestedPage != page {
            requestedPage = page
        }
    }

    private func choosePage(_ page: Int, in rows: [OutlineRow]) {
        requestedPage = page
        let visibleRows = rows[Self.bounds(page: page, count: rows.count)]
        if let selected = controller.selectedItemID, !visibleRows.contains(where: { $0.id == selected }) {
            controller.selectedItemID = nil
        }
    }
}

struct OutlineRowView: View {
    @Environment(\.locale) private var locale
    let item: OutlineItem
    let depth: Int
    @Bindable var outlineController: OutlineController

    var body: some View {
        HStack(spacing: 4) {
            if item.children.isEmpty {
                Color.clear.frame(width: 12, height: 12)
            } else {
                Button(action: toggleCollapsed) {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 12, height: 12)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCollapsed ? Text("Expand") : Text("Collapse"))
            }
            Text(verbatim: Self.displayTitle(item.title, locale: locale))
                .fontWeight(isCurrent ? .semibold : .regular)
                .foregroundStyle(
                    item.title.isEmpty ? AnyShapeStyle(.tertiary) :
                        (isCurrent ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                )
                .lineLimit(1)
        }
        .padding(.leading, CGFloat(depth) * 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { outlineController.activate(item.id) })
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
