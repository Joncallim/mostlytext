import Foundation

/// TextKit paints intermediate input before AppKit publishes a document edit.
/// Keep the committed index for commands. Only the ruler and the active
/// line read these positions. No live string or layout fragments escape.
struct EditorPresentedLines {
    let index: EditorLineIndex
    let mark: Mark?

    init(_ index: EditorLineIndex, mark: Mark? = nil) {
        self.index = index
        self.mark = mark
    }

    /// An edit can change the break just before its first character
    /// (joining a CR to LF) and just after its last character. Every
    /// start strictly outside these two positions is reused.
    struct Mark {
        let span: Range<Int>
        let length: Int
        let shift: Int
        let starts: [Int]
        let preceding: Int
        let lineDelta: Int

        func isCovered(by edit: NSRange?) -> Bool {
            guard let edit, shift == 0, edit.location <= span.lowerBound else { return false }
            return edit.length >= span.upperBound - edit.location
        }

        init(index: EditorLineIndex, text: NSString, span: Range<Int>) {
            self.span = span
            length = text.length
            shift = length - index.utf16Length
            starts = EditorLineIndex.startsTouching(span, in: text)
            preceding = span.lowerBound == 0 ? 0 : index.line(atUTF16Offset: span.lowerBound - 1)
            lineDelta = preceding + starts.count - index.line(atUTF16Offset: span.upperBound - shift)
        }
    }

    var utf16Length: Int {
        mark?.length ?? index.utf16Length
    }

    var lineCount: Int {
        index.lineCount + (mark?.lineDelta ?? 0)
    }

    func line(atUTF16Offset offset: Int) -> Int {
        guard let mark, offset >= mark.span.lowerBound else { return index.line(atUTF16Offset: offset) }
        guard offset <= mark.span.upperBound else {
            return index.line(atUTF16Offset: min(offset, mark.length) - mark.shift) + mark.lineDelta
        }
        return mark.preceding + EditorLineIndex.countStarts(mark.starts, through: offset)
    }

    func numberStarting(at offset: Int) -> Int? {
        guard (0 ... utf16Length).contains(offset) else { return nil }
        let number = line(atUTF16Offset: offset)
        guard mark != nil else {
            return index.lineStartOffsets[number - 1] == offset ? number : nil
        }
        return offset == 0 || number != line(atUTF16Offset: offset - 1) ? number : nil
    }
}
