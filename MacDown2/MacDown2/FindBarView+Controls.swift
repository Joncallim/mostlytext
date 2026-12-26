import SwiftUI

extension FindBarView {
    var recentSearchMenu: some View {
        Menu {
            ForEach(recentQueries.indices, id: \.self) { index in
                Button {
                    guard model.isActive, !hasMarkedInput else { return }
                    model.query = recentQueries[index]
                    if let window = editor()?.textView.window {
                        _ = FindQueryInput.takeFocus(for: model, in: window)
                    }
                } label: {
                    // A search term is authored text, never a localization key.
                    Text(verbatim: recentQueries[index])
                }
            }
            Divider()
            Button("Clear Search History") { onClearRecentQueries() }
        } label: {
            Image(systemName: "clock.arrow.circlepath")
        }
        .disabled(recentQueries.isEmpty)
        .help("Recent Searches")
        .accessibilityLabel("Recent Searches")
        .accessibilityIdentifier("findBarRecentSearches")
    }

    func optionToggle(_ title: String, isOn: Binding<Bool>, help: String) -> some View {
        Toggle(isOn: isOn) {
            Text(verbatim: title)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .frame(minWidth: 20)
        }
        .toggleStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityLabel(Text(verbatim: help))
        .help(help)
    }
}

/// Keep a single set of controls when the document shrinks. Measure inside
/// the vertical scroll view so the ideal height is independent of its limit.
struct FindBarViewport<Content: View>: View {
    let availableHeight: CGFloat
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat?

    var body: some View {
        // Leave room for editable text and the status bar in a short window.
        let limit = max(0, availableHeight - DocumentSplit.minimumReadingHeight)
        ScrollView(.vertical) {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(contentHeight ?? 64, limit))
    }
}

/// Lay out a single editable field and its controls without replacing the
/// field (and its first responder) when the editor pane changes width.
struct FindBarLine: Layout {
    private let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        arrange(subviews, availableWidth: proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let placement = arrange(subviews, availableWidth: bounds.width)
        for (item, frame) in zip(subviews, placement.frames) {
            let origin = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
            item.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, availableWidth: CGFloat?)
        -> (size: CGSize, frames: [CGRect]) {
        let controls = subviews.dropFirst().reduce(CGFloat.zero) {
            $0 + spacing + $1.sizeThatFits(.unspecified).width
        }
        let width = availableWidth.flatMap { $0.isFinite ? max(0, $0) : nil } ?? (320 + controls)
        let inline = width - controls
        let fieldWidth = inline >= 160 ? min(320, inline) : width
        var frames: [CGRect] = []
        var start = 0
        var offset: CGFloat = 0
        var rowTop: CGFloat = 0
        var height: CGFloat = 0
        func alignRow() {
            for index in start ..< frames.count {
                frames[index].origin.y = rowTop + (height - frames[index].height) / 2
            }
        }
        for (index, item) in subviews.enumerated() {
            let limit = index == 0 ? fieldWidth : min(width, item.sizeThatFits(.unspecified).width)
            let size = item.sizeThatFits(ProposedViewSize(width: limit, height: nil))
            if offset > 0, offset + size.width > width {
                alignRow()
                start = index
                rowTop += height + 6
                height = 0
                offset = 0
            }
            frames.append(CGRect(x: offset, y: rowTop, width: size.width, height: size.height))
            offset += size.width + spacing
            height = max(height, size.height)
        }
        alignRow()
        let widest = frames.reduce(width) { max($0, $1.maxX) }
        return (CGSize(width: widest, height: rowTop + height), frames)
    }
}
