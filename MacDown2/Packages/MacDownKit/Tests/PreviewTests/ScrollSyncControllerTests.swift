@testable import Preview
import Testing

@Suite("ScrollSyncController")
@MainActor
struct ScrollSyncControllerTests {
    private func restoreMap() -> ScrollSyncMap {
        ScrollSyncMap(entries: [
            .init(lineRange: 1 ... 1, blockIndex: 0),
            .init(lineRange: 3 ... 3, blockIndex: 1),
            .init(lineRange: 5 ... 5, blockIndex: 2),
        ])
    }

    @Test(arguments: [true, false])
    func restoreUsesTheFirstAvailableMap(mapMounted: Bool) {
        let controller = ScrollSyncController()
        if mapMounted {
            controller.update(map: restoreMap())
        }
        controller.restoreInitialEditorLine(3)
        if !mapMounted {
            #expect(controller.targetPreviewBlock == nil)
            controller.update(map: restoreMap())
            controller.reanchorPreviewAfterContentChange()
        }
        #expect(controller.targetPreviewBlock == PreviewBlockTarget(blockIndex: 1, localProgress: 0))
        #expect(controller.targetPreviewFraction != nil)
        #expect(!controller.animatesNextPreviewScroll)
        #expect(controller.targetSourceLine == nil)
    }

    @Test func editorNavigationWithinAnOldBlockSupersedesItsPixelOffsetOnReplacement() {
        let map = ScrollSyncMap(entries: [.init(lineRange: 1 ... 1800, blockIndex: 0)])
        let controller = ScrollSyncController(map: map, blockHeights: [0: 36000])
        controller.previewContentOffsetDidChange(400)
        #expect(controller.targetSourceLine == 1)
        controller.targetSourceLine = nil
        controller.editorDidScroll(toLine: 1)
        #expect(controller.restoredPreviewTarget()?.offsetWithinBlock == 400)

        // Replace one large paragraph with a tall code block covering
        // the same lines. A jump before parsing must survive that layout.
        controller.editorDidScroll(toLine: 1620)
        #expect(controller.targetPreviewBlock == nil)
        controller.update(map: map)
        controller.update(blockHeights: [0: 32000])
        controller.reanchorPreviewAfterContentChange()
        let target = PreviewBlockTarget(blockIndex: 0, localProgress: 1619.0 / 1799.0)
        #expect(controller.targetPreviewBlock == target)
        #expect((controller.targetPreviewFraction ?? 0) > 0.89)
    }

    @Test func newEditorLineWaitsForLayoutAndDoesNotReplaceANavigation() {
        let controller = ScrollSyncController(map: restoreMap(), blockHeights: [0: 10, 1: 20, 2: 500])
        controller.previewContentOffsetDidChange(115)
        #expect(controller.targetSourceLine == 5)
        controller.retainEditorLineForNextLayout(18)
        #expect(controller.lastVisibleSourceLine == 5)
        #expect(controller.restoredPreviewTarget()?.offsetWithinBlock == 85)
        controller.targetSourceLine = nil
        controller.retainEditorLineForNextLayout(18)
        controller.retainEditorLineForNextLayout(12)
        #expect(controller.targetPreviewBlock == nil)
        #expect(controller.targetPreviewFraction == nil)
        controller.update(map: ScrollSyncMap(entries: [
            .init(lineRange: 1 ... 11, blockIndex: 0),
            .init(lineRange: 12 ... 16, blockIndex: 1),
            .init(lineRange: 17 ... 21, blockIndex: 2),
        ]))
        controller.reanchorPreviewAfterContentChange()
        #expect(controller.targetPreviewBlock == PreviewBlockTarget(blockIndex: 1, localProgress: 0))
        #expect(controller.lastVisibleSourceLine == 12)
        let hold = controller.holdJumpUntilEditorSettles()
        defer { controller.releaseJumpHold(hold) }
        controller.retainEditorLineForNextLayout(1)
        #expect(controller.lastVisibleSourceLine == 12)
    }

    @Test func initialPositionNeverOverridesTheReadersScroll() {
        let controller = ScrollSyncController(map: restoreMap(), blockHeights: [0: 10, 1: 20, 2: 500])
        controller.previewContentOffsetDidChange(115)
        #expect(controller.targetSourceLine == 5)
        controller.restoreInitialEditorLine(3)
        #expect(controller.targetPreviewBlock == nil)
        controller.reanchorPreviewAfterContentChange()
        #expect(controller.targetPreviewBlock == PreviewBlockTarget(blockIndex: 2,
                                                                    localProgress: 0, offsetWithinBlock: 85))

        let editor = ScrollSyncController(map: restoreMap())
        editor.editorDidScroll(toLine: 1)
        editor.restoreInitialEditorLine(3)
        #expect(editor.restoredPreviewTarget()?.blockIndex == 0)
    }

    @Test func aSavedFirstLineSurvivesWithoutIssuingAScrollOrOverridingANewerJump() {
        let controller = ScrollSyncController(map: restoreMap())
        controller.restoreInitialPreviewLine(1)
        #expect(controller.lastVisibleSourceLine == 1)
        #expect(controller.targetPreviewBlock == nil)
        #expect(controller.targetPreviewFraction == nil)
        controller.restoreInitialPreviewLine(5)
        #expect(controller.lastVisibleSourceLine == 1)
        controller.queueHeadingJump(toLine: 3, animated: false) { true }
        #expect(controller.consumeHeadingJump()?.block.blockIndex == 1)
        controller.restoreInitialPreviewLine(1)
        #expect(controller.lastVisibleSourceLine == 3)
    }

    @Test func initialPositionCannotConsumeAJumpOrMoveAClampedViewport() {
        let controller = ScrollSyncController(map: restoreMap())
        controller.restoreInitialEditorLine(1)
        #expect(controller.restoredPreviewTarget() == nil)
        let hold = controller.holdJumpUntilEditorSettles()
        controller.restoreInitialEditorLine(3)
        #expect(controller.restoredPreviewTarget() == nil)
        controller.releaseJumpHold(hold)
        controller.queueHeadingJump(toLine: 5, animated: true) { true }
        controller.restoreInitialEditorLine(3)
        #expect(controller.restoredPreviewTarget() == nil)
        #expect(controller.consumeHeadingJump()?.block.blockIndex == 2)
    }

    @Test func previewFractionForFirstLineIsZero() {
        let blocks = [
            PreviewBlock(kind: .heading(level: 1), source: "# H", lineRange: 1 ... 1),
            PreviewBlock(kind: .paragraph, source: "p1", lineRange: 3 ... 3),
        ]
        let controller = ScrollSyncController(
            map: ScrollSyncMap(blocks: blocks),
            blockHeights: [0: 10, 1: 20]
        )

        #expect(controller.previewFraction(forLine: 1) == 0)
    }

    @Test func previewFractionAtSecondBlockStart() {
        let blocks = [
            PreviewBlock(kind: .heading(level: 1), source: "# H", lineRange: 1 ... 1),
            PreviewBlock(kind: .paragraph, source: "p1", lineRange: 3 ... 3),
        ]
        let controller = ScrollSyncController(
            map: ScrollSyncMap(blocks: blocks),
            blockHeights: [0: 10, 1: 20]
        )

        #expect(controller.previewFraction(forLine: 3) == 10.0 / 30.0)
    }

    @Test func lineForPreviewFractionRoundTrips() {
        let blocks = [
            PreviewBlock(kind: .heading(level: 1), source: "# H", lineRange: 1 ... 1),
            PreviewBlock(kind: .paragraph, source: "p1", lineRange: 3 ... 5),
        ]
        let controller = ScrollSyncController(
            map: ScrollSyncMap(blocks: blocks),
            blockHeights: [0: 10, 1: 30]
        )

        let fraction = controller.previewFraction(forLine: 4)
        #expect(fraction != nil)
        #expect(controller.line(forPreviewFraction: fraction ?? 0) == 4)
    }

    @Test func emptyMapReturnsNoFraction() {
        let controller = ScrollSyncController()
        #expect(controller.previewFraction(forLine: 1) == nil)
        #expect(controller.line(forPreviewFraction: 0.5) == nil)
    }

    @Test func editorScrollPublishesPreviewFraction() {
        let blocks = [
            PreviewBlock(kind: .heading(level: 1), source: "# H", lineRange: 1 ... 1),
            PreviewBlock(kind: .paragraph, source: "p1", lineRange: 3 ... 3),
        ]
        let controller = ScrollSyncController(
            map: ScrollSyncMap(blocks: blocks),
            blockHeights: [0: 10, 1: 20]
        )

        controller.editorDidScroll(toLine: 3)

        #expect(controller.targetPreviewFraction == 10.0 / 30.0)
    }

    @Test func previewScrollPublishesTargetSourceLine() {
        let blocks = [
            PreviewBlock(kind: .heading(level: 1), source: "# H", lineRange: 1 ... 1),
            PreviewBlock(kind: .paragraph, source: "p1", lineRange: 3 ... 3),
        ]
        let controller = ScrollSyncController(
            map: ScrollSyncMap(blocks: blocks),
            blockHeights: [0: 10, 1: 20]
        )

        // Content offset 10 is exactly the start of block 1 (line 3).
        controller.previewContentOffsetDidChange(10)

        #expect(controller.targetSourceLine == 3)
    }

    @Test func measuredHeightIndexKeepsExactBlockBoundarySemantics() {
        let blocks = (0 ..< 1024).map { index in
            PreviewBlock(
                kind: .paragraph,
                source: "block \(index)",
                lineRange: index * 2 + 1 ... index * 2 + 2
            )
        }
        let heights = Dictionary(uniqueKeysWithValues: (0 ..< blocks.count).map { ($0, 10.0) })
        let controller = ScrollSyncController(map: ScrollSyncMap(blocks: blocks), blockHeights: heights)

        // A content offset at the common edge is owned by the later block.
        controller.previewContentOffsetDidChange(5120)
        #expect(controller.targetSourceLine == 1025)
        // Fraction-to-line retains its intentional opposite boundary rule.
        #expect(controller.line(forPreviewFraction: 0.5) == 1024)
    }

    // Regression: block heights are measured asynchronously by the preview, so
    // they are all zero before its first layout pass and again briefly after a
    // re-parse swaps the block list. With every height at zero the resolver's
    // running total never exceeds the reported offset, so it used to fall
    // through and name the LAST block for any offset — which the editor obeyed
    // by scrolling to the end of the document. Observed as the editor snapping
    // to the bottom and refusing to stay scrolled anywhere else.
    @Test func unmeasuredBlockHeightsDoNotResolveEveryScrollToTheLastBlock() {
        let blocks = [
            PreviewBlock(kind: .heading(level: 1), source: "# H", lineRange: 1 ... 1),
            PreviewBlock(kind: .paragraph, source: "p1", lineRange: 3 ... 3),
            PreviewBlock(kind: .paragraph, source: "p2", lineRange: 5 ... 5),
        ]
        let controller = ScrollSyncController(
            map: ScrollSyncMap(blocks: blocks),
            blockHeights: [:] // nothing measured yet
        )

        controller.previewContentOffsetDidChange(250)

        #expect(
            controller.targetSourceLine == nil,
            "With no measured heights there is no valid mapping; must not fall back to the last block"
        )

        // Once heights arrive the mapping works normally again.
        controller.update(blockHeights: [0: 10, 1: 20, 2: 30])
        controller.previewContentOffsetDidChange(10)
        #expect(controller.targetSourceLine == 3)
    }

    // Regression: the "all heights zero" guard above only covers the
    // all-or-nothing case. Blocks measure asynchronously and independently,
    // so it is entirely normal for SOME to be measured while others (often
    // whichever were rendered most recently — the very ones a user is likely
    // to be scrolling toward) are not. The old resolver accumulated an
    // unmeasured block's height as zero and kept walking, which silently
    // folded that block's entire true span into whichever LATER, already-
    // measured block it hit next — misattributing any offset that actually
    // belonged to the unmeasured block.
    //
    // This produced two symptoms that looked unrelated but shared this one
    // cause: scrolling the editor to line 1, whose block is still unmeasured
    // on a freshly typed document, resolved the preview's confirming echo to
    // some later already-measured block instead of block 0 — not recognized
    // as an echo, so it re-targeted the editor there ("scroll to top snaps to
    // the bottom"). And scrolling toward the very end — where the newest
    // blocks are least likely to have measured yet — could resolve the echo
    // to an earlier block than the true last one ("scroll wheel bounces back
    // above the end").
    @Test func unmeasuredBlockIsNotSkippedInFavorOfALaterMeasuredOne() {
        let blocks = [
            PreviewBlock(kind: .heading(level: 1), source: "# A", lineRange: 1 ... 1),
            PreviewBlock(kind: .paragraph, source: "p1", lineRange: 3 ... 3), // unmeasured
            PreviewBlock(kind: .paragraph, source: "p2", lineRange: 5 ... 5),
        ]
        let controller = ScrollSyncController(
            map: ScrollSyncMap(blocks: blocks),
            blockHeights: [0: 10, 2: 20] // block 1 has not measured yet
        )

        // Offset 15 is past block 0's known 10pt span. With block 1 unmeasured
        // there is no way to know whether 15 still falls inside it or past
        // it — but it is provably NOT inside block 2, which the old resolver
        // (treating block 1 as zero-width) would have reported instead.
        controller.previewContentOffsetDidChange(15)

        #expect(
            controller.targetSourceLine == 3,
            "Offset just past block 0 must resolve to the unmeasured block 1, not skip ahead to block 2"
        )
    }
}
