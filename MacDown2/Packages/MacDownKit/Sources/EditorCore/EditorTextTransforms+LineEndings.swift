import FileCore
import Foundation

extension EditorTextTransforms {
    /// One terminator occurrence in UTF-16 coordinates.
    fileprivate struct Terminator {
        let location: Int
        let length: Int
    }

    /// Converts every line terminator in the whole document to `target` as ONE
    /// replacement spanning the first to the last terminator that differs, so
    /// a large file is a single edit and a single undo step. Content between
    /// terminators is reused verbatim. Returns `nil` when every terminator
    /// already equals `target` (or there are none).
    static func convertLineEndingsTransaction(
        text: NSString,
        selection: EditorSelectionSet,
        target: LineEnding
    ) -> EditorEditTransaction? {
        lineEndingConversion(text: text, selection: selection, target: target)?.transaction
    }

    static func lineEndingConversion(
        text: NSString, selection: EditorSelectionSet, target: LineEnding
    ) -> (transaction: EditorEditTransaction, mapping: EditorLineEndingMap)? {
        let targetText = target.text as NSString
        let changed = terminatorsDiffering(from: targetText, in: text)
        guard let first = changed.first, let last = changed.last else { return nil }

        let spanStart = first.location
        let spanEnd = last.location + last.length
        var rebuilt = ""
        var cursor = spanStart
        for terminator in changed {
            rebuilt += text.substring(with: NSRange(location: cursor, length: terminator.location - cursor))
            rebuilt += target.text
            cursor = terminator.location + terminator.length
        }
        rebuilt += text.substring(with: NSRange(location: cursor, length: spanEnd - cursor))
        // Unchanged terminators inside the span were copied as content above.

        let span = NSRange(location: spanStart, length: spanEnd - spanStart)
        let mapping = EditorLineEndingMap(
            span: span, changes: changed, newLength: targetText.length, sourceLength: text.length
        )
        let resultingRanges = selection.ranges.compactMap(mapping.remap)
        guard resultingRanges.count == selection.ranges.count else { return nil }
        let replacement = TextReplacement(
            range: span,
            replacementText: rebuilt
        )
        let transaction = EditorEditTransaction(
            replacements: [replacement],
            undoActionName: String(localized: "Convert Line Endings", bundle: .module),
            resultingSelection: EditorSelectionSet(ranges: resultingRanges, primaryIndex: selection.primaryIndex)
        )
        return (transaction, mapping)
    }

    /// Terminators (CRLF counted as one) whose text is not `target`, in
    /// document order.
    private static func terminatorsDiffering(from target: NSString, in text: NSString) -> [Terminator] {
        let length = text.length
        let targetLength = target.length
        let targetFirst = target.character(at: 0)
        var result: [Terminator] = []
        var index = 0
        while index < length {
            let unit = text.character(at: index)
            if unit == 0x0D {
                let isCRLF = index + 1 < length && text.character(at: index + 1) == 0x0A
                let terminatorLength = isCRLF ? 2 : 1
                if !(terminatorLength == targetLength && targetFirst == 0x0D) {
                    result.append(Terminator(location: index, length: terminatorLength))
                }
                index += terminatorLength
            } else if unit == 0x0A {
                if !(targetLength == 1 && targetFirst == 0x0A) {
                    result.append(Terminator(location: index, length: 1))
                }
                index += 1
            } else {
                index += 1
            }
        }
        return result
    }
}

/// Only the converter constructs this map. Native editing replaces one span,
/// but endpoints inside the copied words are still meaningful to Find.
public struct EditorLineEndingMap: Sendable, Equatable {
    private struct Shift: Sendable, Equatable {
        let end: Int
        let delta: Int
    }

    private let shifts: [Shift]
    let sourceLength: Int
    let span: NSRange
    let replacementLength: Int

    fileprivate init(span: NSRange, changes: [EditorTextTransforms.Terminator], newLength: Int, sourceLength: Int) {
        self.span = span
        self.sourceLength = sourceLength
        var delta = 0
        shifts = changes.map { change in
            delta += newLength - change.length
            return Shift(end: change.location + change.length, delta: delta)
        }
        replacementLength = span.length + delta
    }

    /// The endpoint between a CR and LF lands just after their one-unit
    /// replacement. Each lookup uses the last complete terminator before it.
    public func remap(_ range: NSRange) -> NSRange? {
        guard range.location >= 0, range.length >= 0, range.location <= sourceLength,
              range.length <= sourceLength - range.location else { return nil }
        func position(_ offset: Int) -> Int {
            var low = 0
            var high = shifts.count
            while low < high {
                let middle = low + (high - low) / 2
                if shifts[middle].end <= offset {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return offset + (low == 0 ? 0 : shifts[low - 1].delta)
        }
        let start = position(range.location)
        return NSRange(location: start, length: position(NSMaxRange(range)) - start)
    }
}
