import JSONSupport
import OutlineUI
import SwiftUI

/// One JSON outline row — the format-neutral sibling of `OutlineRowView`
/// (EPIC-11 §3.4). Path-based IDs keep collapse/selection state stable
/// across edits and formatting.
struct JSONOutlineRowView: View {
    let item: ContentOutlineItem
    let depth: Int
    @Bindable var outlineController: OutlineController

    var body: some View {
        let revision = outlineController.jsonRebuildCount
        OutlineRowLabel(
            title: item.title, depth: depth, hasChildren: !item.children.isEmpty,
            collapsed: isCollapsed, current: isCurrent,
            toggle: {
                guard outlineController.jsonRebuildCount == revision else { return }
                toggleCollapsed()
            },
            activate: { outlineController.activateJSON(item.id, from: revision) }
        )
        .accessibilityIdentifier("jsonOutlineRow-\(item.id)")
    }

    private var isCollapsed: Bool {
        outlineController.jsonCollapsedItemIDs.contains(item.id)
    }

    private var isCurrent: Bool {
        outlineController.jsonCurrentItemID == item.id
    }

    func toggleCollapsed() {
        if isCollapsed {
            outlineController.jsonCollapsedItemIDs.remove(item.id)
        } else {
            // A collapsed descendant cannot remain the target of Return.
            if let target = outlineController.jsonSelectedItemID ?? outlineController.jsonCurrentItemID,
               JSONOutlineBuilder.item(withID: target, in: item.children) != nil {
                outlineController.jsonSelectedItemID = item.id
            }
            outlineController.jsonCollapsedItemIDs.insert(item.id)
        }
    }
}

/// The JSON preview pane: the outline tree rendered as the preview content,
/// sharing collapse/selection state with the sidebar through the controller.
struct JSONOutlinePreviewView: View {
    @Bindable var outlineController: OutlineController

    var body: some View {
        switch outlineController.jsonAvailability {
        case .notParsed:
            EmptyView()
                .accessibilityIdentifier("jsonOutlineEmptyState")
        case .invalidJSON:
            invalidState
        case .ready:
            // `.accessibilityIdentifier` on this container is best-effort, not
            // a reliable test hook: a SwiftUI `List` bridges to an AppKit
            // `NSOutlineView`-hosted AX subtree, and empirically its own
            // container-level identifier does not attach the way it does for
            // ordinary SwiftUI views (confirmed via a real accessibility-tree
            // dump — every row keeps its own `jsonOutlineRow-*` identifier
            // correctly, but the List's own identifier is not exposed).
            // `MultiFormatUITests` locates this pane by row content instead.
            let page = JSONOutlinePage(outlineController)
            VStack(spacing: 0) {
                if page.count > 1 {
                    JSONOutlineRangePicker(page: page, controller: outlineController)
                        .padding(.top, 6)
                }
                List(page.rows) { row in
                    JSONOutlineRowView(item: row.item, depth: row.depth, outlineController: outlineController)
                        .listRowInsets(.vertical, 0)
                }
                // Two full ranges can have identical dimensions. Never
                // reuse the previous range's vertical offset for a new one.
                .id(page.index)
                .listStyle(.sidebar)
                .accessibilityIdentifier("jsonOutlinePreviewPane")
            }
        case .unsupportedFormat, .noHeadings:
            EmptyView()
        }
    }

    private var invalidState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Invalid JSON", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
            if let diagnostic = outlineController.jsonDiagnostic {
                Text("Line \(diagnostic.line), column \(diagnostic.column): \(diagnostic.message)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("jsonInvalidState")
    }
}
