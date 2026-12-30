import SwiftUI
import Textual

struct PreviewBlockGeometry: Equatable {
    let ownerID: UUID?
    let blockID: UUID
    let height: CGFloat
    let minY: CGFloat
}

extension TextualMarkdownPreview {
    static let previewPadding: CGFloat = 16

    func updateMountedPages() {
        guard pageWindow.blockCount == displayBlocks.count else { return }
        let offset = max(0, CGFloat(visibleBlockTracker.scrollOffset) - Self.previewPadding)
        let viewportHeight = CGFloat(visibleBlockTracker.viewportHeight)
        let range: Range<Int>
        if let pending = pendingPagedNavigation, pending.landing != .verified {
            guard pending.frameKey == frameKey,
                  let landed = pending.rangeDuringLanding(
                      in: pageWindow, offset: offset, viewportHeight: viewportHeight,
                      intersects: visibleBlockTracker.intersectsViewport(for: pending.blockID, frameKey: frameKey)
                  )
            else { return }
            if pending.landing == .correcting,
               visibleBlockTracker.acceptsLanding(pending, lastBlockID: displayBlocks.last?.id,
                                                  padding: Self.previewPadding) {
                pendingPagedNavigation?.landing = .verified
            }
            range = landed
        } else {
            range = pageWindow.covering(offset: offset, viewportHeight: viewportHeight)
            if let pending = pendingPagedNavigation,
               !range.contains(pending.target.blockIndex / PreviewPagePlan.pageSize) {
                clearNavigation()
            }
        }
        guard range != pageWindow.mounted else { return }
        pageWindow.mount(range)
    }

    /// Scrolls to the position `fraction` names — not always the containing
    /// block's *top* edge, but the point `fraction` falls at *within* that
    /// block, via a proportional `anchor`. Always snapping to the block's top
    /// (the first version of this) discarded that position entirely: for a
    /// block shorter than the viewport the difference is invisible, but for
    /// one taller than the viewport (a long paragraph, a big table), each
    /// small onward scroll re-snapped to the very top of the *same* block, or
    /// jumped to the top of the *next* block the moment the source line
    /// crossed into it — so the block's lower portion could never be brought
    /// into view at all.
    ///
    /// A precise pixel offset (via SwiftUI's `ScrollPosition`) was tried
    /// next, and fixed that — but writing to `ScrollPosition` at the rate
    /// live scroll-sync calls this (many times a second, continuously)
    /// triggered spurious re-layout that Textual's `StructuredText` responds
    /// to by reporting drastically smaller measured heights for blocks far
    /// from the new position, corrupting `blockHeights` for every block
    /// after them and producing wild, wrong jumps — confirmed by the same
    /// corruption never occurring under genuine user-driven preview
    /// scrolling, which never writes to `ScrollPosition` at all. Block-id
    /// anchored `scrollTo` does not share this: it is the same mechanism
    /// genuine user scrolling already proved stable under, just with a
    /// proportional anchor instead of a fixed `.top`.
    ///
    /// Explicit jumps (Outline, Go to Line) still need the same target and
    /// landing verification with Reduce Motion. Suppress the transition
    /// here, after choosing the destination. Live sync is always immediate.
    ///
    /// See `ScrollSyncController.previewScrollTarget(forFraction:viewportHeight:preciseBlock:)`
    /// for why the anchor it returns is 0 (`.top`-equivalent) except when the
    /// target block genuinely overflows the viewport, and why `preciseBlock`
    /// — when the caller has one — is used instead of deriving the block
    /// from `fraction`.
    func scroll(
        to fraction: Double,
        preciseBlock: PreviewBlockTarget?,
        animated: Bool,
        using proxy: ScrollViewProxy,
        viewportHeight: Double
    ) {
        guard let target = controller.previewScrollTarget(
            forFraction: fraction,
            viewportHeight: viewportHeight,
            preciseBlock: preciseBlock
        ), let blockID = displayBlocks[safe: target.blockIndex]?.id
        else {
            return
        }
        let anchor = UnitPoint(x: 0, y: target.anchorY)
        if animated, !reduceMotion {
            withAnimation(.easeInOut(duration: ScrollSyncController.jumpAnimationDuration)) {
                proxy.scrollTo(blockID, anchor: anchor)
            }
        } else {
            proxy.scrollTo(blockID, anchor: anchor)
        }
    }

    func clearNavigation() {
        eagerLanding.cancel()
        landingVerification?.cancel()
        landingVerification = nil
        pendingPagedNavigation = nil
        pagedCoarseTarget = nil
    }

    func schedulePagedReady(_ pending: PreviewPagedNavigation) {
        // Read the settled measurements outside the geometry callback. A
        // neighboring page above the target can change its position without
        // changing its own height. Scroll movement alone must not trigger this.
        Task { @MainActor in
            guard pendingPagedNavigation?.id == pending.id,
                  geometryAuthority.ownsFrame(pending.frameKey),
                  let block = displayBlocks[safe: pending.target.blockIndex],
                  block.id == pending.blockID else { return }
            let index = pending.target.blockIndex
            let page = index / PreviewPagePlan.pageSize
            guard pageWindow.pages.indices.contains(page) else { return }
            let gap = index == 0 ? 0 : PreviewTypography.gapAbove(block.kind)
            let height = CGFloat(heightBatch.measuredHeight(for: block.id)) - gap
            guard height > 0 else { return }
            let signal = PreviewPagedReadySignal(
                requestID: pending.id, blockID: pending.blockID, height: height,
                pageEnd: pageWindow.end(of: page),
                contentOrigin: visibleBlockTracker.contentOrigin(for: block.id, frameKey: pending.frameKey),
                viewportHeight: CGFloat(visibleBlockTracker.viewportHeight)
            )
            guard signal != pagedReadyTarget else { return }
            heightBatch.flush(to: controller)
            pendingPagedNavigation?.ready = signal
        }
    }

    /// A provisional scroll can finish after the target has moved. Check the
    /// result once after the animation, never restart it from a scroll callback.
    func verifyPagedLanding(_ signal: PreviewPagedReadySignal, using proxy: ScrollViewProxy) {
        landingVerification?.cancel()
        landingVerification = Task { @MainActor in
            if pendingPagedNavigation?.animated == true {
                try? await Task.sleep(for: ScrollSyncController.jumpSettleWindow)
            } else {
                await Task.yield()
            }
            guard !Task.isCancelled, pagedReadyTarget == signal, let pending = pendingPagedNavigation,
                  pending.id == signal.requestID, geometryAuthority.ownsFrame(pending.frameKey)
            else { return }
            if visibleBlockTracker.acceptsLanding(pending, lastBlockID: displayBlocks.last?.id,
                                                  padding: Self.previewPadding) {
                pendingPagedNavigation?.landing = .verified
            } else {
                pendingPagedNavigation?.landing = .correcting
                scroll(to: 0, preciseBlock: pending.target, animated: false, using: proxy,
                       viewportHeight: visibleBlockTracker.viewportHeight)
            }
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
                pagedBlockStack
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

    private var pagedBlockStack: some View {
        let blocks = displayBlocks
        let layout = pageWindow.resized(to: blocks.count)
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: layout.leadingExtent).accessibilityHidden(true)
            ForEach(layout.mounted, id: \.self) { index in
                let page = layout.pages[index]
                PreviewPageView(
                    page: page, blocks: blocks, provisionalHeight: layout.extent(of: index)
                ) { blockIndex, block, measured in
                    renderedBlock(at: blockIndex, block: block, onMeasured: measured)
                } onDisappear: { range in
                    visibleBlockTracker.pageDidDisappear(range, frameKey: frameKey)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    guard geometryAuthority.ownsFrame(frameKey),
                          pageWindow.blockCount == blocks.count, pageWindow.mounted.contains(index) else { return }
                    guard pageWindow.needsHeightUpdate(height, for: index) else { return }
                    pageWindow.record(height: height, for: index)
                    updateMountedPages()
                    if let pending = pendingPagedNavigation,
                       index <= pending.target.blockIndex / PreviewPagePlan.pageSize {
                        schedulePagedReady(pending)
                    }
                }
            }
            Color.clear.frame(height: layout.trailingExtent).accessibilityHidden(true)
        }
    }

    func navigatePaged(to target: PreviewBlockTarget, animated: Bool) {
        guard let block = displayBlocks[safe: target.blockIndex] else { return }
        let pending = PreviewPagedNavigation(
            id: UUID(), blockID: block.id, target: target, frameKey: frameKey, animated: animated
        )
        landingVerification?.cancel()
        pendingPagedNavigation = pending
        pagedCoarseTarget = nil
        let pageIndex = target.blockIndex / PreviewPagePlan.pageSize
        if pageWindow.blockCount != displayBlocks.count {
            pageWindow = pageWindow.resized(to: displayBlocks.count)
        }
        pageWindow.mount(
            destination: pageIndex, viewportHeight: CGFloat(visibleBlockTracker.viewportHeight)
        )
        // The eager destination page exists on the next layout pass. A
        // newly mounted target repeats this request from its onAppear.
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
        let adopted = paged && geometryAuthority.ownsFrame(frameKey)
        BlockView(
            block: block,
            sourceIdentity: sourceIdentity,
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
                ownerID: adopted ? blocksFrameID : nil, blockID: block.id,
                height: geometry.size.height,
                minY: paged ? geometry.frame(in: .named("previewScrollContent")).minY : 0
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
        if paged {
            guard pageWindow.mounted.contains(index / PreviewPagePlan.pageSize) else { return }
            visibleBlockTracker.record(
                .init(
                    index: index,
                    minY: Double(geometry.minY),
                    height: contentHeight > 0 ? Double(geometry.height) : 0,
                    topGap: Double(gap)
                ),
                for: block.id, frameKey: frameKey
            )
            if let pending = pendingPagedNavigation,
               pending.blockID == block.id, pending.frameKey == frameKey {
                // A replaced resource host may briefly report only padding.
                // The next real measurement can equal the previous height.
                guard contentHeight > 0 else {
                    pendingPagedNavigation?.ready = nil
                    return
                }
                updateMountedPages()
                if pagedReadyTarget?.height != contentHeight || pagedReadyTarget?.contentOrigin != geometry.minY {
                    schedulePagedReady(pending)
                }
            }
        }
        if reanchorSchedule.measured(id: block.id, height: paged ? contentHeight : geometry.height) {
            heightBatch.flush(to: controller)
            scheduleOwnedReanchor()
        }
    }

    func reanchorAfterLayout(of changedBlockID: UUID?) {
        if usesPages {
            reanchorSchedule.cancel()
            // The changed block can be offscreen and the scroll offset can
            // stay identical. Neither callback is required for restoration.
            if let target = controller.restoredPreviewTarget() {
                navigatePaged(to: target, animated: false)
            }
            return
        }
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

    func previewPhaseDidChange(_ phase: ScrollPhase, using proxy: ScrollViewProxy) {
        geometryAuthority.phaseDidChange(to: phase, frameKey: frameKey)
        if geometryAuthority.allowsGeometry(for: frameKey) {
            reanchorSchedule.cancel()
            clearNavigation()
        } else if !usesPages, phase == .idle {
            checkEagerLanding(using: proxy)
        }
    }

    func previewDidDisappear() {
        guard geometryAuthority.ownsFrame(frameKey) else { return }
        reanchorSchedule.cancel()
    }
}
