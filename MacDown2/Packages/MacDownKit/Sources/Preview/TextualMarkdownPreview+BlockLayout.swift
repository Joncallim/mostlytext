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
    static let previewPadding: CGFloat = 16

    func notePaging(_ event: @autoclosure () -> String) {
        PreviewPagingProbe.shared.note(event(), sourceIdentity: sourceIdentity)
    }

    func updateMountedPages() {
        guard pageWindow.blockCount == displayBlocks.count else { return }
        let offset = max(0, CGFloat(visibleBlockTracker.scrollOffset) - Self.previewPadding)
        let viewportHeight = CGFloat(visibleBlockTracker.viewportHeight)
        let range: Range<Int>
        if let pending = pendingPagedNavigation, awaitingPagedLanding {
            guard pending.frameKey == frameKey,
                  visibleBlockTracker.intersectsViewport(for: pending.blockID, frameKey: frameKey),
                  let landed = pageWindow.landingRange(
                      offset: offset, viewportHeight: viewportHeight,
                      destination: pending.target.blockIndex / PreviewPagePlan.pageSize
                  )
            else { return }
            range = landed
            awaitingPagedLanding = false
            notePaging("landed \(landed) offset=\(Int(offset))")
        } else {
            range = pageWindow.covering(offset: offset, viewportHeight: viewportHeight)
            if let pending = pendingPagedNavigation,
               !range.contains(pending.target.blockIndex / PreviewPagePlan.pageSize) {
                notePaging("cleared: viewport left target page, offset=\(Int(offset)) range=\(range)")
                clearPagedNavigation()
            }
        }
        guard range != pageWindow.mounted else { return }
        notePaging("mount \(range)")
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
    /// `animated` is true only for the outline sidebar's jump-to-heading
    /// (see `ScrollSyncController.jump(toLine:)`); ordinary live scroll-sync
    /// leaves it false so the preview snaps instantly and keeps pace with
    /// the user's own scroll gesture rather than trailing an animation.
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
        if animated {
            withAnimation(.easeInOut(duration: ScrollSyncController.jumpAnimationDuration)) {
                proxy.scrollTo(blockID, anchor: anchor)
            }
        } else {
            proxy.scrollTo(blockID, anchor: anchor)
        }
    }

    func clearPagedNavigation() {
        pendingPagedNavigation = nil
        awaitingPagedLanding = false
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
        notePaging("coarse block=\(pending.target.blockIndex) offset=\(Int(visibleBlockTracker.scrollOffset))")
        proxy.scrollTo(blockID, anchor: .top)
        pagedCoarseTarget = nil
        if heightBatch.hasMeasuredPositiveHeight(for: blockID) {
            schedulePagedReady(pending)
        }
    }

    /// The final alignment of a paged jump. It animates only when the
    /// Preview is already showing the target's page and the target block is
    /// drawn in the viewport, so an animation only ever covers a short
    /// distance.
    ///
    /// A long animated `scrollTo` across unmounted spacer is what stranded
    /// the Preview: the ready signal could arrive while the viewport was
    /// still far away (a block measured on an earlier visit keeps its cached
    /// height, and a newly mounted block's first geometry report can place
    /// it on screen before its page is laid out). The animation then set off
    /// across hundreds of thousands of points; recording the destination
    /// page's real height changed the content size and stopped it part-way,
    /// and because the jump was still waiting to land, nothing moved the
    /// Preview again, leaving it showing blank spacer.
    ///
    /// The distance check uses the Preview's reported scroll offset and the
    /// page's position in the page window, not only block geometry, so one
    /// stale or provisional frame cannot start a long animation. Every other
    /// case scrolls instantly; if the target is still off screen afterwards,
    /// its next geometry report asks again (`recordBlockGeometry`).
    func refinePagedNavigation(
        _ pending: PreviewPagedNavigation, using proxy: ScrollViewProxy, viewportHeight: Double
    ) {
        let animated = pending.animated
            && visibleBlockTracker.intersectsViewport(for: pending.blockID, frameKey: frameKey)
            && viewportIsNearPage(of: pending.target, viewportHeight: viewportHeight)
        notePaging(
            "refine block=\(pending.target.blockIndex) animated=\(animated) " +
                "offset=\(Int(visibleBlockTracker.scrollOffset))"
        )
        scroll(
            to: 0, preciseBlock: pending.target, animated: animated,
            using: proxy, viewportHeight: viewportHeight
        )
    }

    private func viewportIsNearPage(of target: PreviewBlockTarget, viewportHeight: Double) -> Bool {
        guard let span = pageWindow.span(of: target.blockIndex / PreviewPagePlan.pageSize) else { return false }
        let offset = CGFloat(visibleBlockTracker.scrollOffset) - Self.previewPadding
        let reach = CGFloat(max(viewportHeight, 0)) * 2
        return offset >= span.lowerBound - reach && offset <= span.upperBound + reach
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
        let layout = pageWindow.blockCount == blocks.count
            ? pageWindow : PreviewPageWindow(blockCount: blocks.count)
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
                    pageWindow.record(height: height, for: index)
                    updateMountedPages()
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
        notePaging(
            "navigate block=\(target.blockIndex) animated=\(animated) " +
                "offset=\(Int(visibleBlockTracker.scrollOffset)) mounted=\(pageWindow.mounted)"
        )
        pendingPagedNavigation = pending
        awaitingPagedLanding = true
        pagedCoarseTarget = nil
        pagedReadyTarget = nil
        pagedLastMeasuredTargetHeight = nil
        let pageIndex = target.blockIndex / PreviewPagePlan.pageSize
        if pageWindow.blockCount != displayBlocks.count {
            pageWindow = PreviewPageWindow(blockCount: displayBlocks.count)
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
               pending.blockID == block.id, pending.frameKey == frameKey {
                updateMountedPages()
                if !visibleBlockTracker.intersectsViewport(for: block.id, frameKey: frameKey) {
                    // Measured while still off screen, usually because the
                    // destination page mounted before the coarse scroll was
                    // applied. Ask again without consuming this height, so
                    // the report that brings the target on screen still
                    // triggers the final alignment.
                    heightBatch.flush(to: controller)
                    schedulePagedReady(pending)
                } else if pagedLastMeasuredTargetHeight != contentHeight {
                    // The first positive Textual height may be provisional.
                    // Refine once per distinct height until this owner ends.
                    pagedLastMeasuredTargetHeight = contentHeight
                    heightBatch.flush(to: controller)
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
            notePaging("reanchor after measured height")
            controller.reanchorPreviewAfterContentChange()
        }
    }

    func previewPhaseDidChange(_ phase: ScrollPhase) {
        geometryAuthority.phaseDidChange(to: phase, frameKey: frameKey)
        if geometryAuthority.allowsGeometry(for: frameKey) {
            notePaging("cleared: scroll phase \(phase)")
            reanchorSchedule.cancel()
            clearPagedNavigation()
        }
    }

    func previewDidDisappear() {
        guard geometryAuthority.ownsFrame(frameKey) else { return }
        reanchorSchedule.cancel()
    }
}
