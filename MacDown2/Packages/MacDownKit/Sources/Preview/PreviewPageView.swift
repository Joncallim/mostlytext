import SwiftUI

/// One bounded layout unit with eager children. Textual first publishes zero-height
/// StructuredText, so the positive floor keeps the page in the lazy viewport
/// until its own children have had a chance to produce real geometry.
struct PreviewPageView<Content: View>: View {
    let page: PreviewPagePlan.Page
    let blocks: [PreviewBlock]
    let provisionalHeight: CGFloat
    @ViewBuilder let render: (Int, PreviewBlock, @escaping (CGFloat) -> Void) -> Content
    let onDisappear: (Range<Int>) -> Void
    @State private var positiveIDs: Set<UUID> = []

    private var pageIDs: [UUID] {
        page.range.map { blocks[$0].id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(page.range, id: \.self) { index in
                let block = blocks[index]
                render(index, block) { height in
                    if height > 0, !positiveIDs.contains(block.id) {
                        positiveIDs.insert(block.id)
                    } else if height <= 0, positiveIDs.contains(block.id) {
                        positiveIDs.remove(block.id)
                    }
                }
            }
        }
        // The floor is provisional; retaining it after the page is measured
        // would insert a persistent gap and corrupt actual scroll geometry.
        .frame(minHeight: pageIDs.allSatisfy(positiveIDs.contains) ? 0 : provisionalHeight,
               alignment: .topLeading)
        .onChange(of: pageIDs) { _, newIDs in positiveIDs.formIntersection(newIDs) }
        .onDisappear {
            // Restore the provisional floor when this page is mounted again.
            positiveIDs.removeAll()
            onDisappear(page.range)
        }
    }
}
