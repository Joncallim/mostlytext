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
    /// The most recent paged-navigation steps, for a test's timeout message.
    public private(set) var events: [String] = []
    private var lastNotedOffset: Double?
    private let eventLimit = 200

    private init() {}

    public func begin(sourceIdentity: String) {
        self.sourceIdentity = sourceIdentity
        activeIDs.removeAll()
        seenIDs.removeAll()
        peakActiveBlocks = 0
        events.removeAll()
        lastNotedOffset = nil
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

    func note(_ event: @autoclosure () -> String, sourceIdentity identity: String) {
        guard sourceIdentity == identity else { return }
        events.append(event())
        if events.count > eventLimit {
            events.removeFirst(events.count - eventLimit)
        }
    }

    /// Records a scroll-sync step while any test has the probe running.
    public func noteSync(_ event: @autoclosure () -> String) {
        guard let sourceIdentity else { return }
        note("sync " + event(), sourceIdentity: sourceIdentity)
    }

    /// Records a viewport offset only when it moved far from the last one noted.
    func noteOffset(_ offset: Double, sourceIdentity identity: String) {
        guard sourceIdentity == identity else { return }
        guard lastNotedOffset.map({ abs($0 - offset) >= 2000 }) ?? true else { return }
        lastNotedOffset = offset
        note("offset \(Int(offset))", sourceIdentity: identity)
    }

    func disappeared(_ id: UUID, sourceIdentity identity: String) {
        guard sourceIdentity == identity else { return }
        activeIDs.remove(id)
    }
}
