import AppKit
import SwiftUI

/// The command can reveal the split column before its list can take
/// keyboard focus. Keep one request, bound to the original responder.
@MainActor
@Observable
final class OutlineListFocus {
    private(set) var pending: UUID?
    private weak var origin: NSResponder?
    private var document: DocumentActionAuthority?

    func request(in owner: WindowController) {
        origin = owner.window?.firstResponder
        document = DocumentActionAuthority(model: owner.model)
        pending = UUID()
    }

    func cancel() {
        pending = nil
        origin = nil
        document = nil
    }

    func take(_ id: UUID, in owner: WindowController, window: NSWindow) -> Bool {
        guard pending == id else { return false }
        defer { cancel() }
        return owner.window === window && window.isKeyWindow
            && document?.isCurrent(in: owner) == true
            && origin != nil && window.firstResponder === origin
            && (origin as? NSTextInputClient)?.hasMarkedText() != true
            && owner.model.sidebarVisible && owner.model.isSectionExpanded(.outline)
            && owner.fileTreeModel.renamingURL == nil && owner.fileTreeModel.selectedURL == nil
    }
}

/// A background of the list, independent of row count and virtualization.
/// SwiftUI can mount a List while its AppKit split column still has a
/// hidden ancestor. A model visibility change alone is too early.
struct OutlineListReadiness: NSViewRepresentable {
    let ready: (NSWindow) -> Void

    func makeNSView(context _: Context) -> Marker {
        Marker()
    }

    func updateNSView(_ view: Marker, context _: Context) {
        view.ready = ready
        view.schedule()
    }

    static func dismantleNSView(_ view: Marker, coordinator _: ()) {
        view.ready = nil
    }

    final class Marker: NSView {
        var ready: ((NSWindow) -> Void)?
        private var scheduled = false

        override func hitTest(_: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            schedule()
        }

        override func viewDidUnhide() {
            super.viewDidUnhide()
            schedule()
        }

        override func layout() {
            super.layout()
            schedule()
        }

        func schedule() {
            guard !scheduled, ready != nil, window != nil else { return }
            scheduled = true
            // Leave the representable update before changing FocusState.
            Task { @MainActor [weak self] in
                guard let self else { return }
                scheduled = false
                guard let window, !isHiddenOrHasHiddenAncestor, !visibleRect.isEmpty else { return }
                ready?(window)
            }
        }
    }
}

extension WindowController {
    func windowDidResignKey(_: Notification) {
        outlineListFocus.cancel()
    }
}
