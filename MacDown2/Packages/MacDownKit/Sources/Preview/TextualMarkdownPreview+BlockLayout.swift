import SwiftUI
import Textual

struct PreviewBlockGeometry: Equatable {
    let height: CGFloat
    let minY: CGFloat
}

struct PreviewPagedNavigation {
    let id: UUID
    let blockID: UUID
    let target: PreviewBlockTarget
    let frameKey: PreviewBlockFrameKey
    let animated: Bool
}

struct PreviewPagedReadySignal: Equatable {
    let requestID: UUID
    let blockID: UUID
}

extension TextualMarkdownPreview {
    func clearPagedNavigation() {
        pendingPagedNavigation = nil
        pagedCoarseTarget = nil
        pagedReadyTarget = nil
        pagedLastMeasuredTargetHeight = nil
    }

    func schedulePagedReady(_ pending: PreviewPagedNavigation) {
        let requestID = pending.id
        let blockID = pending.blockID
        Task { @MainActor in
            guard pendingPagedNavigation?.id == requestID else { return }
            pagedReadyTarget = PreviewPagedReadySignal(requestID: requestID, blockID: blockID)
        }
    }

    func coarsePagedNavigation(to blockID: UUID?, using proxy: ScrollViewProxy) {
        guard let blockID, let pending = pendingPagedNavigation,
              pending.blockID == blockID, pending.frameKey == frameKey
        else { return }
        // A target near the bottom of an eager page can have no Textual height
        // during its first layout. Make it visible, then refine the offset.
        proxy.scrollTo(blockID, anchor: .top)
        pagedCoarseTarget = nil
        if heightBatch.hasMeasuredPositiveHeight(for: blockID) {
            schedulePagedReady(pending)
        }
    }

    var previewBlockStack: some View {
        Group {
            if usesPages {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(PreviewPagePlan(blockCount: displayBlocks.count).pages) { page in
                        PreviewPageView(page: page, blocks: displayBlocks) { index, block, measured in
                            renderedBlock(at: index, block: block, onMeasured: measured)
                        } onDisappear: { range in
                            visibleBlockTracker.pageDidDisappear(range, frameKey: frameKey)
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
        .textual.mathProperties(.init(textAlignment: .leading))
        .textual.headingStyle(PreviewTypography.HeadingStyle())
    }

    func navigatePaged(to target: PreviewBlockTarget, animated: Bool, using proxy: ScrollViewProxy) {
        guard let block = displayBlocks[safe: target.blockIndex] else { return }
        let pending = PreviewPagedNavigation(
            id: UUID(), blockID: block.id, target: target, frameKey: frameKey, animated: animated
        )
        pendingPagedNavigation = pending
        pagedCoarseTarget = nil
        pagedReadyTarget = nil
        pagedLastMeasuredTargetHeight = nil
        proxy.scrollTo(PreviewPagePlan.pageID(forBlockIndex: target.blockIndex), anchor: .top)
        // The target may already be mounted in this page and emit no new
        // onAppear. Try the block jump now; onAppear retries if it is not yet
        // available after the page jump.
        pagedCoarseTarget = block.id
        if heightBatch.hasMeasuredPositiveHeight(for: block.id),
           visibleBlockTracker.hasFrame(for: block.id, frameKey: frameKey) {
            schedulePagedReady(pending)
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
                if pendingPagedNavigation?.blockID == block.id,
                   pendingPagedNavigation?.frameKey == frameKey {
                    pagedCoarseTarget = block.id
                }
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
        heightBatch.record(
            Double(geometry.height), for: block.id, at: index,
            frameKey: frameKey, controller: controller
        )
        onMeasured(contentHeight)
        guard geometryAuthority.ownsFrame(frameKey) else { return }
        if paged, contentHeight > 0 {
            visibleBlockTracker.record(
                .init(index: index, minY: Double(geometry.minY), height: Double(geometry.height)),
                for: block.id, frameKey: frameKey
            )
            if let pending = pendingPagedNavigation,
               pending.blockID == block.id, pending.frameKey == frameKey,
               pagedLastMeasuredTargetHeight != contentHeight {
                // The first positive Textual height may be provisional.
                // Refine once per distinct height until this owner ends.
                pagedLastMeasuredTargetHeight = contentHeight
                heightBatch.flush(to: controller)
                schedulePagedReady(pending)
            }
        }
        if reanchorSchedule.measured(id: block.id, height: paged ? contentHeight : geometry.height) {
            heightBatch.flush(to: controller)
            scheduleOwnedReanchor()
        }
    }

    func reanchorAfterLayout(of changedBlockID: UUID?) {
        guard !reanchorSchedule.begin(blockID: changedBlockID) else {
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
        geometryAuthority.phaseDidChange(to: phase, frameKey: frameKey)
        if geometryAuthority.allowsGeometry(for: frameKey) {
            reanchorSchedule.cancel()
            clearPagedNavigation()
        }
    }

    func previewDidDisappear() {
        guard geometryAuthority.ownsFrame(frameKey) else { return }
        reanchorSchedule.cancel()
    }
}
