import SwiftUI

/// Distinguishes direct Preview scrolling from geometry emitted while a new
/// parsed frame is taking ownership. A decelerating gesture may overlap a
/// reload, so phase alone cannot authorize an offset callback.
struct PreviewGeometryAuthority {
    private var acceptedFrameKey: PreviewBlockFrameKey?
    private var phase: ScrollPhase = .idle
    private var awaitsDirectGesture = true

    var isAnimating: Bool {
        phase == .animating
    }

    mutating func beginFrame(_ frameKey: PreviewBlockFrameKey) {
        acceptedFrameKey = frameKey
        awaitsDirectGesture = true
    }

    mutating func phaseDidChange(to newPhase: ScrollPhase, frameKey: PreviewBlockFrameKey) {
        guard acceptedFrameKey == frameKey else { return }
        phase = newPhase
        if newPhase == .tracking || newPhase == .interacting {
            awaitsDirectGesture = false
        }
    }

    func allowsGeometry(for frameKey: PreviewBlockFrameKey) -> Bool {
        acceptedFrameKey == frameKey && !awaitsDirectGesture &&
            (phase == .tracking || phase == .interacting || phase == .decelerating)
    }

    func ownsFrame(_ frameKey: PreviewBlockFrameKey) -> Bool {
        acceptedFrameKey == frameKey
    }
}
