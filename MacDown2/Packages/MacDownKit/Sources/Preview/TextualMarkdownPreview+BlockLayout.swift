import SwiftUI
import Textual

struct PreviewBlockGeometry: Equatable {
    let height: CGFloat
    let minY: CGFloat
}

struct PreviewPagedNavigation {
    let blockID: UUID
    let target: PreviewBlockTarget
    let sourceIdentity: String
    let animated: Bool
}

extension TextualMarkdownPreview {
    @ViewBuilder
    var previewBlockStack: some View {
        Group {
            if usesPages {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(PreviewPagePlan(blockCount: displayBlocks.count).pages) { page in
                        PreviewPageView(page: page, blocks: displayBlocks) { index, block, measured in
                            renderedBlock(at: index, block: block, onMeasured: measured)
                        } onDisappear: { range in
                            visibleBlockTracker.pageDidDisappear(range, sourceIdentity: sourceIdentity)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(displayBlocks.enumerated()), id: \.element.id) { index, block in
                        renderedBlock(at: index, block: block) { _ in }
                    }
                }
            }
        }
        // Textual reads this font as its one-times scale for all blocks.
        .font(.system(size: PreviewTypography.baseFontSize))
        .textual.paragraphStyle(PreviewTypography.ParagraphStyle())
        .textual.headingStyle(PreviewTypography.HeadingStyle())
    }

    func navigatePaged(to target: PreviewBlockTarget, animated: Bool, using proxy: ScrollViewProxy) {
        guard let block = displayBlocks[safe: target.blockIndex] else { return }
        pendingPagedNavigation = PreviewPagedNavigation(
            blockID: block.id, target: target, sourceIdentity: sourceIdentity, animated: animated
        )
        pagedReadyTarget = nil
        proxy.scrollTo(PreviewPagePlan.pageID(forBlockIndex: target.blockIndex), anchor: .top)
        if heightBatch.hasMeasuredPositiveHeight(for: block.id),
           visibleBlockTracker.hasFrame(for: block.id, sourceIdentity: sourceIdentity) {
            Task { @MainActor in pagedReadyTarget = block.id }
        }
    }

    @ViewBuilder
    func renderedBlock(
        at index: Int, block: PreviewBlock, onMeasured: @escaping (CGFloat) -> Void
    ) -> some View {
        let paged = PreviewPagePlan.usesPages(blockCount: blocks?.count ?? document?.blocks.count ?? 0)
        BlockView(
            block: block,
            theme: theme,
            linkResolver: linkResolver,
            resourceImageLoader: resourceImageLoader,
            resourceLoadID: resourceLoadID,
            mathContent: mathContent,
            onMathSourceAction: onMathSourceAction,
            onHeadingAction: onHeadingAction,
            mermaidFenceView: mermaidFenceView,
            d2FenceView: d2FenceView,
            graphvizFenceView: graphvizFenceView
        )
        .id(block.id)
        .padding(.top, index == 0 ? 0 : PreviewTypography.gapAbove(block.kind))
        .onGeometryChange(for: PreviewBlockGeometry.self) { geometry in
            PreviewBlockGeometry(
                height: geometry.size.height,
                minY: paged ? geometry.frame(in: .named("previewScrollViewport")).minY : 0
            )
        } action: { geometry in
            let gap = index == 0 ? 0 : PreviewTypography.gapAbove(block.kind)
            let contentHeight = max(0, geometry.height - gap)
            heightBatch.record(Double(geometry.height), for: block.id, at: index, controller: controller)
            onMeasured(contentHeight)
            if paged, contentHeight > 0 {
                visibleBlockTracker.record(
                    .init(index: index, minY: Double(geometry.minY), height: Double(geometry.height)),
                    for: block.id, sourceIdentity: sourceIdentity
                )
                if pendingPagedNavigation?.blockID == block.id,
                   pendingPagedNavigation?.sourceIdentity == sourceIdentity {
                    Task { @MainActor in pagedReadyTarget = block.id }
                }
            }
            if reanchorSchedule.measured(id: block.id, height: paged ? contentHeight : geometry.height) {
                heightBatch.flush(to: controller)
                Task { @MainActor in controller.reanchorPreviewAfterContentChange() }
            }
        }
        .onAppear {
            if paged { PreviewPagingProbe.shared.appeared(block.id, sourceIdentity: sourceIdentity) }
        }
        .onDisappear {
            if paged { PreviewPagingProbe.shared.disappeared(block.id, sourceIdentity: sourceIdentity) }
        }
    }
}
