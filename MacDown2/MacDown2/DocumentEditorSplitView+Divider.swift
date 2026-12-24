import SwiftUI
import Workspace

/// Apply the requested split whenever it fits. Leave room for the ruler,
/// text insets and a short line when the sidebar narrows the document.
/// Resizing never changes the tab's stored preference.
enum DocumentSplit {
    // In a short, narrow split, reserve the two-row status strip,
    // a horizontal scroller for the strip and another for unwrapped
    // text. Keep at least 48 points of source below the scrolling Find dock.
    static let minimumHeight: CGFloat = 164
    static let minimumReadingHeight: CGFloat = 48 + 42 + 2 * 17
    static let minimumPaneWidth: CGFloat = 96
    static let minimumWidth = minimumPaneWidth * 2 + dividerWidth

    static func displayed(_ layout: PreviewLayoutMode, in width: CGFloat) -> PreviewLayoutMode {
        guard case let .split(fraction) = layout, width > dividerWidth else { return layout }
        let usable = width - dividerWidth
        let reserve = min(minimumPaneWidth, usable / 2)
        let requested = width * fraction
        guard requested < reserve || requested > usable - reserve else { return layout }
        return .split(fraction: min(max(reserve, requested), usable - reserve) / width)
    }

    static func dragged(_ layout: PreviewLayoutMode, in width: CGFloat, by travel: CGFloat) -> PreviewLayoutMode {
        let initial = displayed(layout, in: width)
        guard travel != 0, width > dividerWidth, case let .split(origin) = initial else { return layout }
        let proposal = PreviewLayoutMode.split(fraction: origin + travel / width).clamped()
        let result = displayed(proposal, in: width)
        // A drag into an already constrained edge must not replace the
        // preference that will be used when the window gets wider.
        return result == initial ? layout : result
    }
}

extension DocumentEditorSplitView {
    func divider(in geometry: GeometryProxy, layout: PreviewLayoutMode) -> some View {
        Rectangle()
            .fill(.separator)
            .frame(width: dividerWidth)
            .contentShape(Rectangle())
            .gesture(
                // The divider itself moves during a drag. A local translation
                // would count that movement against the next pointer sample.
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($dividerTravel) { value, travel, _ in
                        travel = value.translation.width
                    }
                    .onEnded { value in
                        let result = DocumentSplit.dragged(layout, in: geometry.size.width, by: value.translation.width)
                        guard result != layout, model.tabStore.activeTabID == tab.id,
                              model.tabStore.activeTab?.previewLayout == tab.previewLayout else { return }
                        model.tabStore.setPreviewLayout(result, for: tab.id)
                        coordinator?.scheduleSaveSession()
                    }
            )
            .accessibilityLabel("Resize editor and preview")
    }
}
