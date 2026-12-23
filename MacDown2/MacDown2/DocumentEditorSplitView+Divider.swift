import SwiftUI
import Workspace

/// Apply the requested split whenever it fits. Leave room for the ruler,
/// text insets and a short line when the sidebar narrows the document.
/// Resizing never changes the tab's stored preference.
enum DocumentSplit {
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
        guard width > 0, case let .split(origin) = displayed(layout, in: width) else { return layout }
        return PreviewLayoutMode.split(fraction: origin + travel / width).clamped()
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
                    .onChanged { value in
                        let total = geometry.size.width
                        guard total > 0 else { return }
                        if dragOriginFraction == nil {
                            guard case let .split(currentSplitFraction) = layout else {
                                assertionFailure("Drag origin captured in non-split layout")
                                return
                            }
                            dragOriginFraction = currentSplitFraction
                        }
                        let fraction = (dragOriginFraction ?? 0.5) + value.translation.width / total
                        model.tabStore.setPreviewLayout(
                            .split(fraction: fraction),
                            for: tab.id
                        )
                        coordinator?.scheduleSaveSession()
                    }
                    .onEnded { _ in
                        dragOriginFraction = nil
                    }
            )
            .accessibilityLabel("Resize editor and preview")
    }
}
