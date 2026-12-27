import SwiftUI

/// Keep the same controls, focus and action closures when the detail pane
/// changes width. A long path or an unusually short window must not take
/// the whole editor away from the user.
struct FileNoticeActions<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat?

    var body: some View {
        GeometryReader { proxy in
            // A vertical scroll bar can take 17 points out of a 186-point
            // notice. Keep the full label and reduce the bezel first.
            let compact = proxy.size.width < 225
            let inset: CGFloat = compact ? 2 : 8
            let width = max(0, proxy.size.width - 2 * inset)
            let gutter: CGFloat = NSScroller.preferredScrollerStyle == .legacy ? 17 : 0
            ScrollView([.horizontal, .vertical]) {
                FileNoticeLayout(width: width, buttonWidth: min(width, max(0, proxy.size.width - gutter))) {
                    content
                }
                .buttonStyle(FileNoticeButtonStyle(compact: compact))
                .controlSize(compact ? .small : .regular)
                .padding(inset)
                .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(minHeight: 40, maxHeight: min(max(height ?? 80, 40), 166))
        .layoutPriority(1)
    }
}

/// Keep choices visible when a filename or error fills several lines.
/// Preserve the entire message for scrolling and accessibility.
struct FileNoticeExplanation: View {
    let message: Text

    var body: some View {
        let explanation = message.font(.callout).fixedSize(horizontal: false, vertical: true)
        ViewThatFits(in: .vertical) {
            explanation
            ScrollView { explanation }
                .frame(height: 46)
        }
        .frame(maxHeight: 46)
    }
}

/// The longest compact title takes 161 points before its standard
/// bezel. Keep native keyboard and accessibility handling in both styles.
private struct FileNoticeButtonStyle: PrimitiveButtonStyle {
    let compact: Bool

    func makeBody(configuration: Configuration) -> some View {
        ViewThatFits(in: .horizontal) {
            if !compact {
                Button(configuration).buttonStyle(.automatic).fixedSize()
            }
            Button(configuration).buttonStyle(.automatic).controlSize(.small).fixedSize()
            Button(configuration)
                .buttonStyle(.borderless)
                .font(.system(size: NSFont.smallSystemFontSize))
                .fixedSize()
                .frame(minHeight: 20)
        }
    }
}

/// Measure the native buttons at their full translated widths. Keep the
/// explanation beside them if it fits in two lines. Otherwise use a full
/// row for the message and wrap only between buttons.
private struct FileNoticeLayout: Layout {
    let width: CGFloat
    let buttonWidth: CGFloat
    private let gap: CGFloat = 8

    func sizeThatFits(proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        arrange(subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for (item, frame) in zip(subviews, arrange(subviews).frames) {
            let origin = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
            item.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        guard let message = subviews.first else { return (.zero, []) }
        // Reserve indicator space for each reachable control, not for the
        // explanation. Narrowing the latter can itself force both bars.
        let buttons = subviews.dropFirst().map { $0.sizeThatFits(.init(width: buttonWidth, height: nil)) }
        let available = max(width, buttons.map(\.width).max() ?? 0)
        let room = available - buttons.reduce(CGFloat.zero) { $0 + $1.width + gap }
        let inline = room >= 120 && message.sizeThatFits(.init(width: room, height: nil)).height <= 36
        let messageWidth = inline ? room : available
        let size = message.sizeThatFits(.init(width: messageWidth, height: nil))
        let row = max(size.height, inline ? buttons.map(\.height).max() ?? 0 : 0)
        var frames = [CGRect(x: 0, y: (row - size.height) / 2, width: messageWidth, height: size.height)]
        var left = inline ? room + gap : 0
        var rowTop = inline ? 0 : row + gap
        var bottom = row
        for button in buttons {
            if !inline, left > 0, left + button.width > available {
                left = 0
                rowTop = bottom + gap
            }
            let top = inline ? (row - button.height) / 2 : rowTop
            frames.append(CGRect(x: left, y: top, width: button.width, height: button.height))
            left += button.width + gap
            bottom = max(bottom, top + button.height)
        }
        return (CGSize(width: available, height: bottom), frames)
    }
}
