import Foundation
@testable import Preview
import SwiftUI
import Testing

@Suite("Preview geometry input authority")
struct PreviewGeometryAuthorityTests {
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
