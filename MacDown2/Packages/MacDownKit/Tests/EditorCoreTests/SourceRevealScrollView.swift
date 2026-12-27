import AppKit

/// Intercept a single native scroll or clip read in the mounted reveal tests.
@MainActor
final class SourceRevealScrollView: NSScrollView {
    var onNextRead: (@MainActor () -> Void)?

    override var contentView: NSClipView {
        get {
            let action = onNextRead
            onNextRead = nil
            action?()
            return super.contentView
        }
        set { super.contentView = newValue }
    }
}

/// AppKit can tile a zero-sized clip again before the delayed frame pass.
/// Control one observation without changing its window or document view.
@MainActor
final class ReadingClipView: NSClipView {
    var pendingLayout = false
    var onRead: (@MainActor () -> Void)?

    var onConstraint: (@MainActor () -> Void)?

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        let result = super.constrainBoundsRect(proposedBounds)
        let action = onConstraint
        onConstraint = nil
        action?()
        return result
    }

    override var bounds: NSRect {
        get {
            let action = onRead
            onRead = nil
            action?()
            return pendingLayout ? .zero : super.bounds
        }
        set { super.bounds = newValue }
    }
}
