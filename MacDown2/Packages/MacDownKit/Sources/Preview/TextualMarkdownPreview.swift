import AppKit
import MarkdownEngine
import SwiftUI
import Textual
import Themes

// swiftlint:disable type_body_length
/// A block-sliced Markdown preview backed by Textual.
///
/// The document is rendered one top-level block at a time so that scroll sync
/// can map editor source lines to preview geometry. If Textual fails on a
/// block, that block degrades to plain text rather than crashing the preview.
public struct TextualMarkdownPreview: MarkdownPreviewing {
    public typealias HeadingAction = @MainActor @Sendable (HeadingAnchorIndex.Heading, HeadingAnchorIdentity) -> Void
    public let document: MarkdownDocument?
    public let text: String?
    public let theme: PreviewTheme
    public let linkResolver: PreviewLinkResolver
    public let controller: ScrollSyncController
    /// A live preview host supplies a context-bound loader and changes this ID for each resource lifetime.
    /// Nil keeps the existing renderer behavior until the app's grant routing is activated.
    public let resourceImageLoader: PreviewResourceImageLoader?
    public let resourceLoadID: UUID?

    /// Pre-computed preview blocks, if the caller caches them. When `nil`
    /// (the default) blocks are sliced lazily from `document`/`text`.
    public let blocks: [PreviewBlock]?
    /// Supplied by a caller that retains an immutable block frame. It changes
    /// only when that frame changes, avoiding 25k-block equality work on each
    /// geometry-driven body evaluation. Callers without an owner retain the
    /// structural array comparison.
    public let blocksFrameID: UUID?

    /// Retained initializer input for existing callers. Live source references
    /// now come from the parser-bound math content, never a line extractor.
    public let linkDefinitions: [String]?
    public let mathContent: PreviewMathContent?
    public let onMathSourceAction: (@MainActor @Sendable (UUID, UUID) -> Void)?
    public let onHeadingAction: HeadingAction?

    /// Renders a ```mermaid``` fence's inner diagram source (delimiters
    /// already stripped) as a native view, in place of Textual's ordinary
    /// code-block rendering (epic-20-implementation.md §7.2). `nil` (the
    /// default) — the app's own diagram renderer, and the `AnyView` return
    /// type, are both app-target concerns; this package stays free of any
    /// diagram-rendering dependency beyond the plain `Diagrams` model types
    /// needed to recognize and strip a fence, matching how this package has
    /// no math-rendering dependency either. When `nil`, a mermaid fence
    /// renders exactly like any other code block — never a blank block, a
    /// crash, or a silently dropped diagram.
    public let mermaidFenceView: ((String) -> AnyView)?

    /// Same rationale and shape as `mermaidFenceView`, for ```d2``` fences
    /// (epic-21-implementation.md §3, Slice 4).
    public let d2FenceView: ((String) -> AnyView)?

    /// Same rationale and shape as `mermaidFenceView`, for ```dot```/
    /// ```graphviz``` fences (epic-21-implementation.md §3, Slice 4).
    public let graphvizFenceView: ((String) -> AnyView)?

    public init(
        document: MarkdownDocument?,
        text: String?,
        theme: PreviewTheme,
        linkResolver: PreviewLinkResolver = PreviewLinkResolver(),
        controller: ScrollSyncController = ScrollSyncController(),
        resourceImageLoader: PreviewResourceImageLoader? = nil,
        resourceLoadID: UUID? = nil,
        blocks: [PreviewBlock]? = nil,
        blocksFrameID: UUID? = nil,
        linkDefinitions: [String]? = nil,
        mermaidFenceView: ((String) -> AnyView)? = nil,
        d2FenceView: ((String) -> AnyView)? = nil,
        graphvizFenceView: ((String) -> AnyView)? = nil,
        mathContent: PreviewMathContent? = nil,
        onMathSourceAction: (@MainActor @Sendable (UUID, UUID) -> Void)? = nil,
        onHeadingAction: HeadingAction? = nil
    ) {
        self.document = document
        self.text = text
        self.theme = theme
        self.linkResolver = linkResolver
        self.controller = controller
        self.resourceImageLoader = resourceImageLoader
        self.resourceLoadID = resourceLoadID
        self.blocks = blocks
        self.blocksFrameID = blocksFrameID
        self.linkDefinitions = linkDefinitions
        self.mathContent = mathContent
        self.onMathSourceAction = onMathSourceAction
        self.onHeadingAction = onHeadingAction
        self.mermaidFenceView = mermaidFenceView
        self.d2FenceView = d2FenceView
        self.graphvizFenceView = graphvizFenceView
    }

    /// Per-block measured heights, keyed by position in ``displayBlocks``.
    /// Fed to ``ScrollSyncController`` so it can map editor lines to preview
    /// scroll offsets. Cleared whenever the block list changes.
    @State var heightBatch = PreviewHeightBatch()
    @State var geometryAuthority = PreviewGeometryAuthority()
    @State var reanchorSchedule = PreviewReanchorSchedule()
    @State var visibleBlockTracker = PreviewVisibleBlockTracker()
    @State private var previousBlockIDs: Set<UUID> = []
    @State var pendingPagedNavigation: PreviewPagedNavigation?
    @State var pagedCoarseTarget: UUID?
    @State var pagedReadyTarget: PreviewPagedReadySignal?
    @State var pagedLastMeasuredTargetHeight: CGFloat?

    var sourceIdentity: String {
        "\(document?.revision ?? -1):\(document?.sourceSHA256 ?? "unbound")"
    }

    var displayBlocks: [PreviewBlock] {
        blocks ?? computedBlocks
    }

    var frameKey: PreviewBlockFrameKey {
        if let blocksFrameID {
            return PreviewBlockFrameKey(ownerID: blocksFrameID, boundSourceIdentity: nil, fallbackBlocks: nil)
        }
        if blocks == nil, document?.sourceSHA256 != nil {
            return PreviewBlockFrameKey(ownerID: nil, boundSourceIdentity: sourceIdentity, fallbackBlocks: nil)
        }
        return PreviewBlockFrameKey(ownerID: nil, boundSourceIdentity: nil, fallbackBlocks: displayBlocks)
    }

    var usesPages: Bool {
        PreviewPagePlan.usesPages(blockCount: displayBlocks.count)
    }

    private var computedBlocks: [PreviewBlock] {
        guard let document, let text else { return [] }
        return PreviewBlock.blocks(from: document, text: text)
    }

    /// Small documents retain eager layout. Large documents use lazy pages,
    /// each with a positive provisional extent and at most 64 eager Textual
    /// children; their Preview-driven source position comes from actual
    /// visible block frames rather than a sum of unloaded block heights.
    public var body: some View {
        // `GeometryReader` measures the viewport OUTSIDE the `ScrollView`,
        // not as its direct child. A `GeometryReader` placed directly inside
        // a `ScrollView` has no intrinsic content size of its own, so it
        // collapses to the viewport's height and reports that fixed size
        // upward — the scroll view then believes the content is exactly
        // viewport-tall even though the `VStack` inside actually overflows
        // it, and never becomes scrollable for documents taller than one
        // screen. Measuring here and passing the value down as a `minHeight`
        // floor (not the content's actual height) avoids that collapse while
        // still filling the viewport for short documents.
        GeometryReader { viewportGeometry in
            ScrollViewReader { proxy in
                ScrollView {
                    ZStack(alignment: .topLeading) {
                        // Fill the entire scrollable document view with the
                        // theme background. Without this, an empty document
                        // leaves the NSScrollView's default material/clear
                        // content area visible, which produces a vertical band
                        // in dark mode.
                        theme.background.swiftUIColor
                            .frame(
                                minWidth: 0,
                                maxWidth: .infinity,
                                minHeight: viewportGeometry.size.height
                            )

                        previewBlockStack
                            .padding(16)
                            .frame(
                                minWidth: 0,
                                maxWidth: .infinity,
                                minHeight: viewportGeometry.size.height,
                                alignment: .topLeading
                            )
                            .background(theme.background.swiftUIColor)
                    }
                }
                .coordinateSpace(name: "previewScrollViewport")
                .background(theme.background.swiftUIColor)
                .onScrollPhaseChange { _, newPhase in previewPhaseDidChange(newPhase) }
                .onScrollGeometryChange(for: Double.self) { geometry in
                    geometry.contentOffset.y
                } action: { _, newOffset in
                    // The reset itself is the first reliable post-layout
                    // signal when the changed block is outside the viewport.
                    // Restore after that geometry turn, before another pane
                    // can treat its transient zero offset as user input.
                    if geometryAuthority.ownsFrame(frameKey), reanchorSchedule.geometryChanged() {
                        let token = reanchorSchedule.generation
                        Task { @MainActor in
                            guard reanchorSchedule.isCurrent(token), geometryAuthority.ownsFrame(frameKey)
                            else { return }
                            controller.reanchorPreviewAfterContentChange()
                        }
                    }
                    // Source replacement, first layout and scrollTo all emit
                    // geometry. Only an actual Preview interaction may drive
                    // the editor; otherwise a transient zero offset sends
                    // both panes to the start of the document.
                    guard geometryAuthority.allowsGeometry(for: frameKey) else { return }
                    if usesPages {
                        let key = frameKey
                        Task { @MainActor in
                            await Task.yield()
                            guard geometryAuthority.allowsGeometry(for: key),
                                  let visible = visibleBlockTracker.topVisibleBlock(
                                      frameKey: key, viewportHeight: Double(viewportGeometry.size.height)
                                  )
                            else { return }
                            controller.previewVisibleBlockDidChange(
                                index: visible.index, offsetWithinBlock: visible.offset
                            )
                        }
                    } else {
                        controller.previewDirectContentOffsetDidChange(newOffset)
                    }
                }
                .onAppear {
                    geometryAuthority.beginFrame(frameKey)
                    let currentBlocks = displayBlocks
                    previousBlockIDs = Set(currentBlocks.map(\.id))
                    visibleBlockTracker.beginFrame(frameKey, blocks: currentBlocks)
                    visibleBlockTracker.setViewportHeight(Double(viewportGeometry.size.height))
                    heightBatch.reconcile(with: currentBlocks, frameKey: frameKey, controller: controller)
                    controller.update(map: ScrollSyncMap(blocks: currentBlocks))
                    reanchorAfterLayout(of: currentBlocks.first?.id)
                }
                .onChange(of: frameKey) { _, _ in
                    let newBlocks = displayBlocks
                    geometryAuthority.beginFrame(frameKey)
                    visibleBlockTracker.beginFrame(frameKey, blocks: newBlocks)
                    visibleBlockTracker.setViewportHeight(Double(viewportGeometry.size.height))
                    clearPagedNavigation()
                    // Drop only the stale *tail* — entries past the new block
                    // count would otherwise inflate the scroll map's totals
                    // once the document gets shorter. Surviving entries are
                    // kept deliberately: `onGeometryChange` only fires when a
                    // block's height actually changes, so clearing the whole
                    // dictionary here (as this first did) left every height at
                    // zero until something happened to resize, and a zeroed
                    // map makes every preview scroll resolve to the last
                    // block — which drags the editor to the end of the
                    // document on every sync.
                    heightBatch.reconcile(with: newBlocks, frameKey: frameKey, controller: controller)
                    controller.update(map: ScrollSyncMap(blocks: newBlocks))
                    let anchorID = newBlocks.first { !previousBlockIDs.contains($0.id) }?.id ??
                        newBlocks.first?.id
                    previousBlockIDs = Set(newBlocks.map(\.id))
                    reanchorAfterLayout(of: anchorID)
                }
                .onChange(of: viewportGeometry.size.height) { _, height in
                    visibleBlockTracker.setViewportHeight(Double(height))
                    if reanchorSchedule.viewportHeightDidChange(
                        height,
                        localOffset: controller.lastPreviewLocalOffset ?? 0
                    ) {
                        scheduleOwnedReanchor()
                    }
                }
                .onChange(of: controller.targetPreviewFraction) { _, fraction in
                    guard !usesPages else { return }
                    guard let fraction else { return }
                    let animated = controller.animatesNextPreviewScroll
                    let preciseBlock = controller.targetPreviewBlock
                    controller.animatesNextPreviewScroll = false
                    scroll(
                        to: fraction,
                        preciseBlock: preciseBlock,
                        animated: animated,
                        using: proxy,
                        viewportHeight: Double(viewportGeometry.size.height)
                    )
                    controller.targetPreviewFraction = nil
                    controller.targetPreviewBlock = nil
                }
                .onChange(of: controller.targetPreviewBlock) { _, target in
                    guard usesPages, let target else { return }
                    navigatePaged(to: target, animated: controller.animatesNextPreviewScroll, using: proxy)
                    controller.animatesNextPreviewScroll = false
                    controller.targetPreviewFraction = nil
                    controller.targetPreviewBlock = nil
                }
                .onChange(of: pagedReadyTarget) { _, signal in
                    guard let signal, let pending = pendingPagedNavigation,
                          pending.id == signal.requestID, pending.blockID == signal.blockID,
                          pending.frameKey == frameKey
                    else { return }
                    scroll(
                        to: 0, preciseBlock: pending.target, animated: pending.animated,
                        using: proxy, viewportHeight: Double(viewportGeometry.size.height)
                    )
                    pagedReadyTarget = nil
                }
                .onChange(of: pagedCoarseTarget) { _, blockID in
                    coarsePagedNavigation(to: blockID, using: proxy)
                }
                .onChange(of: controller.headingJumpID) { _, id in
                    guard id != nil, let target = controller.consumeHeadingJump() else { return }
                    // The precise source block is authoritative. Its fraction
                    // fallback is unused, including before heights are measured.
                    if usesPages {
                        navigatePaged(to: target.block, animated: target.animated, using: proxy)
                    } else {
                        scroll(
                            to: 0, preciseBlock: target.block, animated: target.animated,
                            using: proxy, viewportHeight: Double(viewportGeometry.size.height)
                        )
                    }
                }
                .onDisappear {
                    previewDidDisappear()
                    clearPagedNavigation()
                }
            }
        }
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
    private func scroll(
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
        #if RELEASE_PREVIEW_PROBE
            if displayBlocks.count == 300 {
                print(
                    "atomic anchor scroll",
                    target.blockIndex,
                    target.anchorY,
                    fraction,
                    preciseBlock as Any,
                    controller.totalHeight
                )
            }
        #endif
        if animated {
            withAnimation(.easeInOut(duration: ScrollSyncController.jumpAnimationDuration)) {
                proxy.scrollTo(blockID, anchor: anchor)
            }
        } else {
            proxy.scrollTo(blockID, anchor: anchor)
        }
    }
}

// swiftlint:enable type_body_length
