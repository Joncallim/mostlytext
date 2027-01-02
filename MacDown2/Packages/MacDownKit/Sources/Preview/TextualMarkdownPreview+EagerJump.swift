import SwiftUI

/// The animation can finish after its nominal duration. A native clip
/// reset can also stop it at the original position without reporting
/// idle. Keep only the request, never a view or scroll proxy.
@MainActor
final class PreviewEagerLanding {
    struct Request {
        let target: PreviewBlockTarget
        let line: Int
    }

    private var pending: Request?
    private var origin: Double?
    private var elapsed = false
    private var travelled = false

    func begin(_ target: PreviewBlockTarget, line: Int, replacing layout: PreviewReanchorSchedule) {
        // First motion can otherwise wake the previous layout's restore.
        // Its immediate scroll would cancel this jump's only landing check.
        layout.cancel()
        pending = Request(target: target, line: line)
        origin = nil
        elapsed = false
        travelled = false
    }

    func cancel() {
        pending = nil
    }

    /// Take the request at most once, after both the normal settle
    /// window and either the final frame or an observed return.
    func takeIfReady(
        offset: Double, animating: Bool, movingFrom previousOffset: Double? = nil, deadlineReached: Bool = false
    ) -> Request? {
        guard let pending else { return nil }
        if deadlineReached {
            elapsed = true
        }
        // A reparse clears the frame's measurements even when the clip
        // does not move. Only its first motion reports the actual origin.
        if origin == nil {
            origin = previousOffset
        }
        let atOrigin = origin.map { abs($0 - offset) <= 1 } ?? false
        if origin != nil, !atOrigin {
            travelled = true
        }
        guard elapsed, !animating || (travelled && atOrigin) else { return nil }
        self.pending = nil
        return pending
    }
}

extension TextualMarkdownPreview {
    /// Animating a jump to the current position can leave SwiftUI in the
    /// animating phase until a wheel gesture starts. The next idle event
    /// then cuts off the rest of that gesture. Still send the command
    /// and verify the landing if layout changes underneath it.
    private func needsEagerMotion(_ target: PreviewBlockTarget?, viewportHeight: Double) -> Bool {
        let key = frameKey
        guard let target, geometryAuthority.ownsFrame(key),
              let block = displayBlocks[safe: target.blockIndex] else { return true }
        let gap = target.blockIndex == 0 ? 0 : PreviewTypography.gapAbove(block.kind)
        return controller.shouldAnimateEagerJump(
            target, measuredOffset: visibleBlockTracker.measuredOffset(for: key),
            viewportHeight: viewportHeight, insets: (Self.previewPadding, gap)
        )
    }

    func scrollEager(
        to fraction: Double, preciseBlock: PreviewBlockTarget?, animated: Bool,
        using proxy: ScrollViewProxy, viewportHeight: Double
    ) {
        visibleBlockTracker.recordWheelOffset(nil, frameKey: frameKey)
        landingVerification?.cancel()
        eagerLanding.cancel()
        let animate = animated && needsEagerMotion(preciseBlock, viewportHeight: viewportHeight)
        scroll(to: fraction, preciseBlock: preciseBlock, animated: animate,
               using: proxy, viewportHeight: viewportHeight)
        guard animated, let target = preciseBlock, let line = controller.lastVisibleSourceLine else { return }
        eagerLanding.begin(target, line: line, replacing: reanchorSchedule)
        landingVerification = Task { @MainActor in
            try? await Task.sleep(for: ScrollSyncController.jumpSettleWindow)
            guard !Task.isCancelled else { return }
            checkEagerLanding(using: proxy, deadlineReached: true)
        }
    }

    func checkEagerLanding(
        using proxy: ScrollViewProxy, movingFrom previousOffset: Double? = nil, deadlineReached: Bool = false
    ) {
        let key = frameKey
        guard geometryAuthority.ownsFrame(key),
              let request = eagerLanding.takeIfReady(
                  offset: visibleBlockTracker.scrollOffset, animating: geometryAuthority.isAnimating,
                  movingFrom: previousOffset, deadlineReached: deadlineReached
              ),
              let block = displayBlocks[safe: request.target.blockIndex] else { return }
        // Leave the geometry callback before reading its final measurements.
        // The same cancellation path handles gestures, another jump, frame
        // replacement and disappearance, including during this last turn.
        landingVerification = Task { @MainActor in
            guard !Task.isCancelled, geometryAuthority.ownsFrame(key),
                  !geometryAuthority.allowsGeometry(for: key) else { return }
            let height = visibleBlockTracker.viewportHeight
            let gap = request.target.blockIndex == 0 ? 0 : PreviewTypography.gapAbove(block.kind)
            heightBatch.flush(to: controller)
            guard controller.missedEagerJump(
                request.target, line: request.line, offset: visibleBlockTracker.scrollOffset,
                viewportHeight: height, insets: (Self.previewPadding, gap)
            ) else { return }
            visibleBlockTracker.recordWheelOffset(nil, frameKey: key)
            scroll(to: 0, preciseBlock: request.target, animated: false, using: proxy, viewportHeight: height)
        }
    }
}
