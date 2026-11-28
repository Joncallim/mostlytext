import Foundation

/// Stable, source-order page boundaries for the large-document Preview.
/// Pages are layout units; block IDs remain the source/navigation identity.
struct PreviewPagePlan: Equatable {
    struct Page: Identifiable, Equatable {
        let range: Range<Int>
        var id: Int {
            range.lowerBound
        }
    }

    static let eagerBlockLimit = 512
    static let pageSize = 64

    let pages: [Page]

    init(blockCount: Int) {
        pages = stride(from: 0, to: blockCount, by: Self.pageSize).map { start in
            Page(range: start ..< min(start + Self.pageSize, blockCount))
        }
    }

    static func usesPages(blockCount: Int) -> Bool {
        blockCount > eagerBlockLimit
    }

    static func pageID(forBlockIndex index: Int) -> Int {
        (index / pageSize) * pageSize
    }
}
