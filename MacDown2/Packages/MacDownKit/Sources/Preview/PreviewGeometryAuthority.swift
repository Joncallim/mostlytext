import SwiftUI

/// Distinguishes direct Preview scrolling from geometry emitted while a new
/// parsed frame is taking ownership. A decelerating gesture may overlap a
/// reload, so phase alone cannot authorize an offset callback.
struct PreviewGeometryAuthority {
    private var acceptedSourceIdentity: String?
    private var phase: ScrollPhase = .idle
    private var awaitsDirectGesture = true

    mutating func beginFrame(_ sourceIdentity: String) {
        acceptedSourceIdentity = sourceIdentity
        awaitsDirectGesture = true
    }

    mutating func phaseDidChange(to newPhase: ScrollPhase, sourceIdentity: String) {
        phase = newPhase
        if acceptedSourceIdentity == sourceIdentity,
           newPhase == .tracking || newPhase == .interacting {
            awaitsDirectGesture = false
        }
    }

    func allowsGeometry(for sourceIdentity: String) -> Bool {
        acceptedSourceIdentity == sourceIdentity && !awaitsDirectGesture &&
            (phase == .tracking || phase == .interacting || phase == .decelerating)
    }

    func ownsFrame(_ sourceIdentity: String) -> Bool {
        acceptedSourceIdentity == sourceIdentity
    }
}
