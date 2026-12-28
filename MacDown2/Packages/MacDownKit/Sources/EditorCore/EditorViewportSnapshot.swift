import AppKit

/// The editor state preserved across a clean external replacement.
///
/// Both the selected range and all editor range APIs are UTF-16 based.
public struct EditorViewportSnapshot: Equatable, Sendable {
    public let selectedRange: NSRange
    public let scrollOffset: CGFloat
    /// The source location at the top of the viewport when it was captured.
    /// A disk replacement can change TextKit's frame metrics before a raw
    /// offset is safe to restore, while this location remains meaningful.
    public let topVisibleUTF16Offset: Int?
    /// Vertical distance from that fragment's top to the clip origin. A
    /// wrapped source line can span several visible rows; preserving only
    /// its source location would snap the reader to its first row.
    public let topVisibleFragmentOffset: CGFloat?

    public init(
        selectedRange: NSRange,
        scrollOffset: CGFloat,
        topVisibleUTF16Offset: Int? = nil,
        topVisibleFragmentOffset: CGFloat? = nil
    ) {
        self.selectedRange = selectedRange
        self.scrollOffset = scrollOffset
        self.topVisibleUTF16Offset = topVisibleUTF16Offset
        self.topVisibleFragmentOffset = topVisibleFragmentOffset
    }

    func readingOrigin(in frame: CGRect, inset: CGFloat, restoring: Bool) -> CGFloat {
        // A shorter wrap must not push the reader into another paragraph.
        var offset = topVisibleFragmentOffset ?? 0
        if restoring, offset >= frame.height || offset < -inset {
            offset = 0
        }
        // The fragment begins inside NSTextView's vertical inset. Add it
        // only when converting back to a clip origin.
        return max(0, frame.minY + inset + offset)
    }
}

/// A delayed render can move a paragraph after restoration. Follow a
/// chosen paragraph, or report the text now visible at a saved pixel.
@MainActor
final class RestoredViewport {
    weak var clip: NSClipView?
    weak var window: NSWindow?
    private var origin: NSPoint
    let revision: UInt64
    let snapshot: EditorViewportSnapshot
    var check: Task<Void, Never>?
    private weak var reporter: EditorView.Coordinator?
    private var reportedOffset: Int?

    func recordReport(_ offset: Int, from coordinator: EditorView.Coordinator) {
        guard snapshot.topVisibleUTF16Offset == nil else { return }
        reporter = coordinator
        reportedOffset = offset
    }

    /// A pixel restore never chose a source location. Keep the clip in place
    /// and let Preview and Outline follow the newly measured paragraph.
    func reportIfChanged(_ offset: Int, in editor: EditorTextSystem) {
        guard let reporter, reporter.system === editor, editor.textView.delegate === reporter,
              let reportedOffset, offset != reportedOffset else { return }
        self.reportedOffset = offset
        reporter.onScrollChange?(offset)
    }

    init(snapshot: EditorViewportSnapshot, clip: NSClipView, window: NSWindow, revision: UInt64) {
        self.snapshot = snapshot
        self.clip = clip
        self.window = window
        self.revision = revision
        origin = clip.bounds.origin
    }

    func beforeContraction(from old: NSSize, to new: NSSize) -> NSRect? {
        guard old.width == new.width, old.height > new.height, let clip else { return nil }
        let bounds = clip.bounds
        guard bounds.origin == origin, !bounds.isEmpty else { return nil }
        return bounds
    }

    /// AppKit can push the clip up to the new bottom inside setFrameSize.
    /// Follow only that move. Never infer navigation from a new height alone.
    func acceptContraction(from previous: NSRect?) {
        guard let previous, let clip, let window else { return }
        let current = clip.bounds
        guard previous.origin == origin, current.size == previous.size,
              current.minX == previous.minX, current.minY < previous.minY else { return }
        let limit = clip.constrainBoundsRect(previous).minY
        guard limit < previous.minY, abs(limit - current.minY) <= 1 / window.backingScaleFactor,
              current == clip.bounds, previous.origin == origin else { return }
        origin = current.origin
    }

    func stillVisible(in editor: EditorTextSystem) -> Bool {
        guard let clip, let window, let scroll = editor.scrollView,
              scroll.contentView === clip, clip.documentView === editor.textView else { return false }
        let position = clip.bounds.origin
        let pixel = 1 / window.backingScaleFactor
        return abs(position.y - origin.y) <= pixel && abs(position.x - origin.x) <= pixel &&
            editor.textView.window === window && editor.scrollView === scroll && !editor.isDetachedFromEditorView &&
            !editor.textView.hasMarkedText() && snapshot.selectedRange == editor.selectedRange &&
            revision == editor.editRevision
    }
}

extension EditorTextSystem {
    /// Only a requested source paragraph can follow a temporary frame
    /// contraction. A saved pixel offset never authorizes another move.
    var restoredParagraph: RestoredViewport? {
        restoredViewport?.snapshot.topVisibleUTF16Offset == nil ? nil : restoredViewport
    }
}
