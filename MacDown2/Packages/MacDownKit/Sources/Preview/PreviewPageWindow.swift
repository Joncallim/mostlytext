import Foundation

/// Estimates describe unmounted space only. A jump mounts the requested
/// page by source index before ScrollViewReader aligns its actual block.
struct PreviewPageWindow {
    private static let estimatedBlockHeight: CGFloat = 30

    let blockCount: Int
    let pages: [PreviewPagePlan.Page]
    private var ends: [CGFloat]
    private(set) var center = 0

    init(blockCount: Int = 0) {
        self.blockCount = blockCount
        pages = PreviewPagePlan(blockCount: blockCount).pages
        ends = pages.map { CGFloat($0.range.upperBound) * Self.estimatedBlockHeight }
    }

    var mounted: Range<Int> {
        guard !pages.isEmpty else { return 0 ..< 0 }
        return max(0, center - 1) ..< min(pages.count, center + 2)
    }

    var leadingExtent: CGFloat {
        start(of: mounted.lowerBound)
    }

    var trailingExtent: CGFloat {
        (ends.last ?? 0) - start(of: mounted.upperBound)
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

    mutating func mount(around page: Int) {
        center = min(max(page, 0), max(0, ends.count - 1))
    }

    mutating func record(height: CGFloat, for page: Int) {
        guard ends.indices.contains(page), height.isFinite, height > 0 else { return }
        let change = height - extent(of: page)
        guard change != 0 else { return }
        for index in page ..< ends.count {
            ends[index] += change
        }
    }

    private func start(of page: Int) -> CGFloat {
        page == 0 ? 0 : ends[page - 1]
    }
}
