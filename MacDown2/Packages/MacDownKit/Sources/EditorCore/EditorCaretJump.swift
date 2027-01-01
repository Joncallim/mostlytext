import AppKit

/// The animation's original y coordinate can be wrong once TextKit lays out
/// the destination. Keep the source position valid for this explicit jump
/// only, even when a later jump selects the very same character.
final class EditorCaretJump {
    let range: NSRange
    let revision: UInt64

    init(range: NSRange, revision: UInt64) {
        self.range = range
        self.revision = revision
    }

    /// A later range measurement can move the insertion by the accumulated
    /// error of all preceding paragraph estimates. Only settle the complete
    /// prefix when its source line count and UTF-16 length are bounded.
    func precedingParagraphs(in lines: EditorLineIndex) -> NSRange? {
        guard range.length == 0, range.location > 0, range.location < lines.utf16Length else { return nil }
        let preceding = lines.line(atUTF16Offset: range.location) - 1
        guard (1 ... 384).contains(preceding) else { return nil }
        let end = lines.lineStartOffsets[preceding]
        guard end <= 4096 else { return nil }
        return NSRange(location: 0, length: end)
    }

    /// An insertion point can have zero width, so rectangle intersection
    /// alone cannot tell us whether it is on screen. Leave a little context
    /// above a recovered line and let the clip view constrain the result.
    static func correction(for caret: CGRect, in visible: CGRect, includeRowAbove: Bool = false) -> CGPoint? {
        guard !visible.isEmpty, caret.height > 0, caret.minX.isFinite, caret.minY.isFinite,
              caret.maxY.isFinite else { return nil }
        var origin = visible.origin
        let room = max(0, visible.height - caret.height)
        let context = min(caret.height, room / 2)
        // At a paragraph boundary AppKit can report the insertion one
        // row above the glyph. Keep both visible even on a repeat jump.
        let proposed = caret.minY - context
        // An edit can align a fractional scroll offset to the next pixel.
        // Round toward the preceding row only if the current one still fits.
        let rounded = (caret.minY - caret.height).rounded(.down)
        let aligned = includeRowAbove && rounded >= caret.minY - room ? rounded : proposed
        let top = includeRowAbove ? aligned : caret.minY
        if top < visible.minY || caret.maxY > visible.maxY {
            origin.y = max(0, aligned)
        }
        if caret.minX < visible.minX || caret.minX >= visible.maxX {
            origin.x = max(0, caret.minX - visible.width / 2)
        }
        return origin == visible.origin ? nil : origin
    }
}
