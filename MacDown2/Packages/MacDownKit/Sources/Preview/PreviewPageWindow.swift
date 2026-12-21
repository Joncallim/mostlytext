import Foundation

/// Estimates describe unmounted space only. A jump mounts the requested
/// page by source index before ScrollViewReader aligns its actual block.
struct PreviewPageWindow {
    private static let estimatedBlockHeight: CGFloat = 30

    let blockCount: Int
    let pages: [PreviewPagePlan.Page]
    private var ends: [CGFloat]
    private(set) var mounted: Range<Int>

    init(blockCount: Int = 0) {
        self.blockCount = blockCount
        pages = PreviewPagePlan(blockCount: blockCount).pages
        ends = pages.map { CGFloat($0.range.upperBound) * Self.estimatedBlockHeight }
        mounted = 0 ..< min(2, pages.count)
    }

    /// The view can lay out the new blocks before the parent's frame change
    /// runs. Keep the existing neighborhood mounted in both passes. Lengths
    /// carried forward here reserve space only, never source coordinates.
    func resized(to count: Int) -> Self {
        guard count != blockCount else { return self }
        var result = Self(blockCount: count)
        guard PreviewPagePlan.usesPages(blockCount: blockCount),
              PreviewPagePlan.usesPages(blockCount: count) else { return result }

        // Only complete pages have the same boundaries after a size change.
        let common = min(count, blockCount) / PreviewPagePlan.pageSize
        let adjustment = start(of: common) - result.start(of: common)
        for index in result.pages.indices {
            result.ends[index] = index < common ? ends[index] : result.ends[index] + adjustment
        }
        let upper = min(mounted.upperBound, result.pages.count)
        result.mounted = max(0, upper - mounted.count) ..< upper
        return result
    }

    var leadingExtent: CGFloat {
        start(of: mounted.lowerBound)
    }

    var trailingExtent: CGFloat {
        (ends.last ?? 0) - start(of: mounted.upperBound)
    }

    func end(of page: Int) -> CGFloat {
        ends[page]
    }

    func extent(of page: Int) -> CGFloat {
        ends[page] - start(of: page)
    }

    func page(at offset: CGFloat) -> Int {
        var lower = 0
        var upper = ends.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if ends[middle] <= offset {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return min(lower, max(0, ends.count - 1))
    }

    func covering(offset: CGFloat, viewportHeight: CGFloat) -> Range<Int> {
        guard !pages.isEmpty else { return 0 ..< 0 }
        let firstVisible = page(at: offset)
        let lastVisible = page(at: (offset + max(0, viewportHeight)).nextDown)
        return max(0, firstVisible - 1) ..< min(pages.count, max(firstVisible, lastVisible) + 2)
    }

    /// During a page jump SwiftUI can report an offset from the previous
    /// layout. It cannot settle the jump while it would unmount the target.
    func landingRange(offset: CGFloat, viewportHeight: CGFloat, destination: Int) -> Range<Int>? {
        let range = covering(offset: offset, viewportHeight: viewportHeight)
        return range.contains(destination) ? range : nil
    }

    mutating func mount(_ pages: Range<Int>) {
        mounted = pages
    }

    mutating func mount(destination page: Int, viewportHeight: CGFloat) {
        guard ends.indices.contains(page) else { return }
        let maxOffset = max(0, (ends.last ?? 0) - viewportHeight)
        mounted = covering(offset: min(start(of: page), maxOffset), viewportHeight: viewportHeight)
    }

    /// A page extent is the difference of two cumulative positions. Feeding
    /// it back as a minimum height can shift the next measurement by a few
    /// representable steps at that document position, even on a static page.
    /// Reject those echoes before touching view state, preserving real reflow.
    func needsHeightUpdate(_ height: CGFloat, for page: Int) -> Bool {
        guard ends.indices.contains(page), height.isFinite, height > 0 else { return false }
        return abs(height - extent(of: page)) > 4 * ends[page].ulp
    }

    mutating func record(height: CGFloat, for page: Int) {
        guard needsHeightUpdate(height, for: page) else { return }
        let change = height - extent(of: page)
        for index in page ..< ends.count {
            ends[index] += change
        }
    }

    private func start(of page: Int) -> CGFloat {
        page == 0 ? 0 : ends[page - 1]
    }
}

struct PreviewPagedNavigation {
    let id: UUID
    let blockID: UUID
    let target: PreviewBlockTarget
    let frameKey: PreviewBlockFrameKey
    let animated: Bool

    /// A provisional intersection is not a landing. SwiftUI can report
    /// the old offset again before the measured scroll or its correction.
    enum Landing {
        case measuring, correcting, verified
    }

    var landing: Landing = .measuring

    func rangeDuringLanding(in window: PreviewPageWindow, offset: CGFloat,
                            viewportHeight: CGFloat, intersects: Bool) -> Range<Int>? {
        guard intersects else { return nil }
        return window.landingRange(offset: offset, viewportHeight: viewportHeight,
                                   destination: target.blockIndex / PreviewPagePlan.pageSize)
    }

    var ready: PreviewPagedReadySignal? {
        didSet {
            if oldValue != ready {
                landing = .measuring
            }
        }
    }
}

struct PreviewPagedReadySignal: Equatable {
    let requestID: UUID
    let blockID: UUID
    let height: CGFloat
    let pageEnd: CGFloat
    let contentOrigin: Double?
    let viewportHeight: CGFloat
}
