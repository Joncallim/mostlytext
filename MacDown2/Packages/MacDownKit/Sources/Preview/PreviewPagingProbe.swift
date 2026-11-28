import Foundation

/// Disabled-by-default native acceptance counter. It observes actual block
/// mount/unmount callbacks, not page-plan size or scheduled rendering work.
@MainActor
public final class PreviewPagingProbe {
    public static let shared = PreviewPagingProbe()

    private var sourceIdentity: String?
    private var activeIDs: Set<UUID> = []
    private var seenIDs: Set<UUID> = []
    public private(set) var peakActiveBlocks = 0

    private init() {}

    public func begin(sourceIdentity: String) {
        self.sourceIdentity = sourceIdentity
        activeIDs.removeAll()
        seenIDs.removeAll()
        peakActiveBlocks = 0
    }

    public func stop() {
        sourceIdentity = nil
        activeIDs.removeAll()
    }

    public var activeBlockCount: Int {
        activeIDs.count
    }

    public var realizedBlockCount: Int {
        seenIDs.count
    }

    func appeared(_ id: UUID, sourceIdentity identity: String) {
        guard sourceIdentity == identity else { return }
        activeIDs.insert(id)
        seenIDs.insert(id)
        peakActiveBlocks = max(peakActiveBlocks, activeIDs.count)
    }

    func disappeared(_ id: UUID, sourceIdentity identity: String) {
        guard sourceIdentity == identity else { return }
        activeIDs.remove(id)
    }
}
