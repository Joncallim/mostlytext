@testable import Preview
import SwiftUI
import Testing

@Suite("Preview geometry input authority")
struct PreviewGeometryAuthorityTests {
    @Test func reloadDuringDecelerationCannotPublishItsLayoutOffset() {
        var authority = PreviewGeometryAuthority()
        authority.beginFrame("first")
        authority.phaseDidChange(to: .tracking, sourceIdentity: "first")
        authority.phaseDidChange(to: .decelerating, sourceIdentity: "first")
        #expect(authority.allowsGeometry(for: "first"))

        // The new frame can emit geometry before its onChange callback, then
        // while the prior wheel gesture is still decelerating.
        #expect(!authority.allowsGeometry(for: "replacement"))
        authority.beginFrame("replacement")
        #expect(!authority.allowsGeometry(for: "replacement"))
        authority.phaseDidChange(to: .decelerating, sourceIdentity: "replacement")
        #expect(!authority.allowsGeometry(for: "replacement"))

        authority.phaseDidChange(to: .tracking, sourceIdentity: "replacement")
        #expect(authority.allowsGeometry(for: "replacement"))
    }
}
