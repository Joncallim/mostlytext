import Foundation
@testable import Preview
import SwiftUI
import Testing

@Suite("Preview geometry input authority")
struct PreviewGeometryAuthorityTests {
    @MainActor
    @Test func wheelMovementCanOutlastTheInteractingPhase() {
        let tracker = PreviewVisibleBlockTracker()
        var authority = PreviewGeometryAuthority()
        let frame = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let other = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        tracker.beginFrame(frame, blocks: [])
        authority.beginFrame(frame)

        func accepts(_ offset: Double) -> Bool {
            authority.allowsGeometry(
                for: frame, confirmedWheel: tracker.takeWheelOffset(matching: offset, frameKey: frame)
            )
        }

        tracker.recordWheelOffset(3975, frameKey: frame)
        #expect(!accepts(3975))
        authority.phaseDidChange(to: .interacting, frameKey: frame)
        #expect(accepts(3965))
        authority.phaseDidChange(to: .idle, frameKey: frame)
        for position in [3945.0, 3935.0] {
            tracker.recordWheelOffset(position, frameKey: frame)
            #expect(accepts(position))
            #expect(!accepts(position))
        }
        tracker.recordWheelOffset(3925, frameKey: other)
        #expect(!accepts(3925))
        tracker.recordWheelOffset(3925, frameKey: frame)
        #expect(!accepts(0))
        #expect(!accepts(3925))
        // A programmatic correction can land at exactly the offset
        // that was about to arrive from the wheel.
        tracker.recordWheelOffset(3925, frameKey: frame)
        tracker.recordWheelOffset(nil, frameKey: frame)
        #expect(!accepts(3925))
        tracker.recordWheelOffset(3925, frameKey: frame)
        authority.phaseDidChange(to: .animating, frameKey: frame)
        #expect(!accepts(3925))
        tracker.recordWheelOffset(3925, frameKey: frame)
        tracker.beginFrame(other, blocks: [])
        #expect(!tracker.takeWheelOffset(matching: 3925, frameKey: other))
    }

    @Test func oldGestureCannotAuthorizeNewContributionFrameWithSameSource() {
        var authority = PreviewGeometryAuthority()
        let first = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let replacement = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        authority.beginFrame(first)
        authority.phaseDidChange(to: .tracking, frameKey: first)
        #expect(authority.allowsGeometry(for: first))

        authority.beginFrame(replacement)
        // The callback can belong to the old view tree while its source bytes
        // and revision still match the newly published contribution frame.
        authority.phaseDidChange(to: .tracking, frameKey: first)
        #expect(!authority.allowsGeometry(for: replacement))
        authority.phaseDidChange(to: .tracking, frameKey: replacement)
        #expect(authority.allowsGeometry(for: replacement))
        authority.phaseDidChange(to: .idle, frameKey: first)
        #expect(authority.allowsGeometry(for: replacement))
    }

    @Test func reloadDuringDecelerationCannotPublishItsLayoutOffset() {
        var authority = PreviewGeometryAuthority()
        let first = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        let replacement = PreviewBlockFrameKey(ownerID: UUID(), boundSourceIdentity: nil, fallbackBlocks: nil)
        authority.beginFrame(first)
        authority.phaseDidChange(to: .tracking, frameKey: first)
        authority.phaseDidChange(to: .decelerating, frameKey: first)
        #expect(authority.allowsGeometry(for: first))

        // The new frame can emit geometry before its onChange callback, then
        // while the prior wheel gesture is still decelerating.
        #expect(!authority.allowsGeometry(for: replacement))
        authority.beginFrame(replacement)
        #expect(!authority.allowsGeometry(for: replacement))
        authority.phaseDidChange(to: .decelerating, frameKey: replacement)
        #expect(!authority.allowsGeometry(for: replacement))

        authority.phaseDidChange(to: .tracking, frameKey: replacement)
        #expect(authority.allowsGeometry(for: replacement))
    }
}
