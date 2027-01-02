import AppKit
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

    func allowsGeometry(for frameKey: PreviewBlockFrameKey, confirmedWheel: Bool = false) -> Bool {
        acceptedFrameKey == frameKey && !awaitsDirectGesture &&
            (phase == .tracking || phase == .interacting || phase == .decelerating ||
                (phase == .idle && confirmedWheel))
    }

    func ownsFrame(_ frameKey: PreviewBlockFrameKey) -> Bool {
        acceptedFrameKey == frameKey
    }
}

/// SwiftUI can report idle between ticks of a single wheel gesture.
/// AppKit reports the user-driven clip change before the corresponding
/// geometry. Observe only the scroll view containing this Preview.
struct PreviewWheelObserver: NSViewRepresentable {
    let tracker: PreviewVisibleBlockTracker
    let frameKey: PreviewBlockFrameKey

    func makeNSView(context _: Context) -> Receiver {
        Receiver()
    }

    func updateNSView(_ view: Receiver, context _: Context) {
        view.attach(tracker: tracker, frame: frameKey)
    }

    static func dismantleNSView(_ view: Receiver, coordinator _: Void) {
        view.detach()
    }

    final class Receiver: NSView {
        private weak var tracker: PreviewVisibleBlockTracker?
        private weak var scroll: NSScrollView?
        private var frameKey: PreviewBlockFrameKey?

        func attach(tracker: PreviewVisibleBlockTracker, frame: PreviewBlockFrameKey) {
            self.tracker = tracker
            frameKey = frame
            connect()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            connect()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            connect()
        }

        private func connect() {
            let owner = window == nil ? nil : enclosingScrollView
            guard owner !== scroll else { return }
            disconnect()
            guard let owner, tracker != nil else { return }
            scroll = owner
            NotificationCenter.default.addObserver(
                self, selector: #selector(wheelMoved(_:)), name: NSScrollView.didLiveScrollNotification, object: owner
            )
        }

        func detach() {
            disconnect()
            tracker = nil
            frameKey = nil
        }

        private func disconnect() {
            guard let scroll else { return }
            if let frameKey {
                tracker?.recordWheelOffset(nil, frameKey: frameKey)
            }
            NotificationCenter.default.removeObserver(
                self, name: NSScrollView.didLiveScrollNotification, object: scroll
            )
            self.scroll = nil
        }

        @objc private func wheelMoved(_ notification: Notification) {
            guard let scroll, notification.object as AnyObject === scroll,
                  enclosingScrollView === scroll, let window, window === scroll.window,
                  let event = NSApp.currentEvent, event.type == .scrollWheel, event.window === window,
                  event.momentumPhase.isEmpty, let frameKey else { return }
            tracker?.recordWheelOffset(scroll.documentVisibleRect.minY, frameKey: frameKey)
        }
    }
}
