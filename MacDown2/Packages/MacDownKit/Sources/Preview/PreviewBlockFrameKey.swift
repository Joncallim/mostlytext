import Foundation

/// Equality is constant-time for production's immutable, owner-tagged block
/// snapshot; direct package callers retain full structural comparison.
struct PreviewBlockFrameKey: Equatable, Sendable {
    let ownerID: UUID?
    let boundSourceIdentity: String?
    let fallbackBlocks: [PreviewBlock]?
}
