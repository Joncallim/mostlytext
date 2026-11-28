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
        let paged = usesPages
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
            recordBlockGeometry(geometry, at: index, block: block, paged: paged, onMeasured: onMeasured)
        }
        .onAppear {
            if paged {
                PreviewPagingProbe.shared.appeared(block.id, sourceIdentity: sourceIdentity)
            }
        }
        .onDisappear {
            if paged {
                PreviewPagingProbe.shared.disappeared(block.id, sourceIdentity: sourceIdentity)
            }
        }
    }

    private func recordBlockGeometry(
        _ geometry: PreviewBlockGeometry, at index: Int, block: PreviewBlock, paged: Bool,
        onMeasured: @escaping (CGFloat) -> Void
    ) {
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
                // The second jump needs the measured height to preserve a
                // position inside a tall block. Publish it before the ready
                // signal can consume and clear the pending target.
                heightBatch.flush(to: controller)
                Task { @MainActor in pagedReadyTarget = block.id }
            }
        }
        if reanchorSchedule.measured(id: block.id, height: paged ? contentHeight : geometry.height) {
            heightBatch.flush(to: controller)
            scheduleOwnedReanchor()
        }
    }

    func reanchorAfterLayout(of changedBlockID: UUID?, viewportHeight: CGFloat) {
        let localOffset = controller.lastPreviewLocalOffset ?? 0
        let requiredHeight = localOffset > 0 ? CGFloat(localOffset) + viewportHeight : nil
        guard !reanchorSchedule.begin(blockID: changedBlockID, requiredHeight: requiredHeight) else {
            controller.reanchorPreviewAfterContentChange()
            return
        }
        guard let changedBlockID else { return }
        if heightBatch.hasMeasuredPositiveHeight(for: changedBlockID),
           reanchorSchedule.measured(id: changedBlockID, height: 1) {
            scheduleOwnedReanchor()
        }
    }

    func scheduleOwnedReanchor() {
        let token = reanchorSchedule.generation
        let identity = sourceIdentity
        Task { @MainActor in
            guard reanchorSchedule.isCurrent(token), identity == sourceIdentity else { return }
            controller.reanchorPreviewAfterContentChange()
        }
    }

    func previewPhaseDidChange(_ phase: ScrollPhase) {
        geometryAuthority.phaseDidChange(to: phase, sourceIdentity: sourceIdentity)
        if geometryAuthority.allowsGeometry(for: sourceIdentity) {
            reanchorSchedule.cancel()
        }
    }

    func previewDidDisappear() {
        guard geometryAuthority.ownsFrame(sourceIdentity) else { return }
        reanchorSchedule.cancel()
    }
}
