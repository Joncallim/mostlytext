import Foundation

/// Maintains UTF-16 logical line-start offsets for one document's live text.
///
/// A "logical line" is a source line as delimited by LF, CRLF, or a bare CR
/// (classic Mac OS 9 line endings) — never a wrapped visual line. Powers the
/// gutter, status bar, Go to Line/Column, and logical-line commands
/// (Duplicate/Move/Sort/Join/Trim).
///
/// Unlike `MarkdownEngine.SourceMap` (which this type's line/column
/// convention otherwise matches: UTF-16 internally, character counts for
/// user-facing display), `EditorLineIndex` treats a bare `\r` as a line
/// terminator in its own right — E22's Go to Line/Column acceptance
/// criterion is "correct for LF/CRLF/CR," and `SourceMap` only truly
/// distinguishes LF/CRLF (a lone `\r` never starts a new line under its
/// `\n`-only scan). `SourceMap` is Markdown-parse-debounced and rebuilt
/// wholesale on every reparse; `EditorLineIndex` is edited incrementally on
/// every keystroke and must never rescan more than the affected span.
public struct EditorLineIndex: Sendable, Equatable {
    /// UTF-16 offset at which each 1-based logical line starts.
    /// `lineStartOffsets[0]` is line 1 and is always 0. Count == lineCount.
    public private(set) var lineStartOffsets: [Int]

    /// Total UTF-16 length of the indexed text.
    public private(set) var utf16Length: Int

    public var lineCount: Int {
        lineStartOffsets.count
    }

    private static let chunkCapacity = 16384

    public init(text: NSString) {
        let length = text.length
        if length >= Self.chunkCapacity {
            lineStartOffsets = Self.fullScan(text, length: length)
            utf16Length = length
        } else {
            (lineStartOffsets, utf16Length) = Self.scan(text, from: 0, to: length, firstLineStart: 0)
        }
    }

    /// Full rebuild for whole-document replacement, reload and history replay.
    /// Ordinary edits patch the affected span instead.
    public mutating func rebuild(text: NSString) {
        self = EditorLineIndex(text: text)
    }

    /// Shift existing starts for a descending set of disjoint edits that was validated against the old text:
    /// neither removed nor inserted content has a line terminator, and neither boundary touches a CR/LF seam.
    /// Each old start is visited once; a zero-width insertion at a line start keeps that start at its old offset.
    mutating func applyLineNeutralEdits(_ descending: [TextReplacement]) {
        let ascending = descending.reversed()
        var editIndex = ascending.startIndex
        var shift = 0
        for lineIndex in lineStartOffsets.indices {
            let oldStart = lineStartOffsets[lineIndex]
            while editIndex < ascending.endIndex {
                let edit = ascending[editIndex]
                let end = NSMaxRange(edit.range)
                guard end < oldStart || (end == oldStart && edit.range.length > 0) else { break }
                shift += (edit.replacementText as NSString).length - edit.range.length
                editIndex = ascending.index(after: editIndex)
            }
            lineStartOffsets[lineIndex] = oldStart + shift
        }
        while editIndex < ascending.endIndex {
            let edit = ascending[editIndex]
            shift += (edit.replacementText as NSString).length - edit.range.length
            editIndex = ascending.index(after: editIndex)
        }
        utf16Length += shift
    }

    /// Incremental update from one edit: `editedRange` is the UTF-16 range
    /// that was replaced, expressed in the *previous* text's coordinates;
    /// `replacementUTF16Length` is the UTF-16 length of what replaced it;
    /// `newText` is the full text after the edit.
    ///
    /// Only rescans the line(s) touching the edit, plus one full untouched
    /// line of margin on EACH side, so a terminator that would otherwise
    /// straddle the rescan boundary is always resolved entirely inside the
    /// rescanned span, never split across it. The trailing margin handles
    /// e.g. an edit inserting a trailing `\r` immediately before old content
    /// beginning with `\n`, which only becomes a real CRLF pair after the
    /// edit. The LEADING margin exists for the mirror case: an edit whose
    /// `location` sits exactly at the start of a line preceded by a lone-CR
    /// terminator, where new content beginning with `\n` would combine with
    /// that untouched preceding CR into a new CRLF — a rescan starting
    /// exactly at the edit would never re-examine that preceding CR at all.
    /// Every line beyond both margins is O(1) shifted by the edit's length
    /// delta, never rescanned.
    public mutating func applying(editedRange: NSRange, replacementUTF16Length: Int, newText: NSString) {
        let delta = replacementUTF16Length - editedRange.length
        let oldEditEnd = editedRange.location + editedRange.length

        let startLine = line(atUTF16Offset: editedRange.location)
        let touchedEndLine = oldEditEnd >= utf16Length ? lineCount : line(atUTF16Offset: oldEditEnd)
        // One extra untouched line of margin on each side (see doc comment above).
        let rescanStartLine = max(1, startLine - 1)
        let marginEndLine = min(lineCount, touchedEndLine + 1)

        let prefixCount = rescanStartLine - 1 // lines 1...prefixCount are strictly before the edit; unaffected.

        let rescanStart = lineStartOffsets[rescanStartLine - 1]
        let hasOldTail = marginEndLine < lineCount
        let oldTailStart = hasOldTail ? lineStartOffsets[marginEndLine] : utf16Length
        let rescanEnd = oldTailStart + delta

        var (rescanned, _) = Self.scan(
            newText,
            from: rescanStart,
            to: max(rescanStart, rescanEnd),
            firstLineStart: rescanStart
        )
        // The margin guarantees the terminator ending the line just before
        // `oldTailStart` lies entirely inside the rescanned window, so the
        // scan legitimately finds it. The tail below supplies the same
        // shifted start, so remove that duplicate before assembling the array.
        if hasOldTail, rescanned.last == rescanEnd {
            rescanned.removeLast()
        }
        lineStartOffsets = replacingOffsets(
            prefixCount: prefixCount,
            rescanned: rescanned,
            tailStart: hasOldTail ? marginEndLine : lineCount,
            delta: delta
        )
        utf16Length += delta
    }

    private func replacingOffsets(prefixCount: Int, rescanned: [Int], tailStart: Int, delta: Int) -> [Int] {
        let rebuiltCount = prefixCount + rescanned.count
        let tailCount = lineCount - tailStart
        // Allocate a separate, initialized array so older snapshots keep their
        // offsets. Copy complete ranges and shift the tail without per-offset
        // calls to Array.append.
        var updated = [Int](repeating: 0, count: rebuiltCount + tailCount)
        updated.withUnsafeMutableBufferPointer { destination in
            lineStartOffsets.withUnsafeBufferPointer { source in
                guard let output = destination.baseAddress, let prior = source.baseAddress else {
                    preconditionFailure("A line index always has a first line")
                }
                output.update(from: prior, count: prefixCount)
                rescanned.withUnsafeBufferPointer { middle in
                    if let repaired = middle.baseAddress {
                        (output + prefixCount).update(from: repaired, count: middle.count)
                    }
                }
                guard tailCount > 0 else { return }
                let oldTail = prior + tailStart
                let newTail = output + rebuiltCount
                if delta == 0 {
                    newTail.update(from: oldTail, count: tailCount)
                } else {
                    var index = 0
                    while index < tailCount {
                        newTail[index] = oldTail[index] + delta
                        index += 1
                    }
                }
            }
        }
        return updated
    }

    /// 1-based line containing the given UTF-16 offset (binary search,
    /// matching `SourceMap.line(atUTF16Offset:)`'s convention: offsets past
    /// the end clamp to the last line, negative offsets clamp to line 1).
    public func line(atUTF16Offset offset: Int) -> Int {
        guard offset >= 0 else { return 1 }
        guard offset < utf16Length else { return lineCount }
        return Self.countStarts(lineStartOffsets, through: offset)
    }

    static func countStarts(_ starts: [Int], through offset: Int) -> Int {
        var low = 0
        var high = starts.count
        while low < high {
            let mid = low + (high - low) / 2
            if starts[mid] <= offset {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    /// Logical starts in the closed interval between the replacement
    /// boundaries. Scan one preceding unit to include changes to a CRLF
    /// pair, and leave any start beyond the far boundary to the suffix.
    static func startsTouching(_ span: Range<Int>, in text: NSString) -> [Int] {
        let first = max(0, span.lowerBound - 1)
        var starts = scan(text, from: first, to: span.upperBound, firstLineStart: 0).0
        if span.lowerBound > 0 {
            starts.removeFirst()
        }
        if let last = starts.last, last > span.upperBound {
            starts.removeLast()
        }
        return starts
    }

    /// UTF-16 range of one logical line's content, excluding its terminator
    /// (unlike `SourceMap.utf16Range(ofLines:)`, which deliberately keeps a
    /// lone `\r` as line content and only excludes a final `\n` — see this
    /// type's header comment). Needs `text` to measure the terminator's
    /// actual width (1 unit for LF/CR, 2 for CRLF), since `EditorLineIndex`
    /// stores only offsets.
    public func utf16Range(ofLine line: Int, in text: NSString) -> NSRange {
        guard line >= 1, line <= lineCount else { return NSRange(location: utf16Length, length: 0) }
        let start = lineStartOffsets[line - 1]
        guard line < lineCount else {
            return NSRange(location: start, length: max(0, utf16Length - start))
        }
        let nextLineStart = lineStartOffsets[line]
        let terminatorWidth = Self.terminatorWidth(endingAt: nextLineStart, in: text)
        return NSRange(location: start, length: max(0, nextLineStart - start - terminatorWidth))
    }

    /// The width, in UTF-16 units, of the line terminator immediately
    /// preceding `nextLineStart` (which is, by construction, always
    /// immediately after some terminator — every `lineStartOffsets` entry
    /// past the first is one). 2 for a CRLF pair, else 1.
    private static func terminatorWidth(endingAt nextLineStart: Int, in text: NSString) -> Int {
        guard nextLineStart >= 2 else { return min(1, nextLineStart) }
        let previous = text.character(at: nextLineStart - 1)
        if previous == 0x0A, text.character(at: nextLineStart - 2) == 0x0D {
            return 2
        }
        return 1
    }

    /// 1-based character (not UTF-16 unit) column for user-facing display —
    /// counts extended grapheme clusters between the line start and
    /// `offset`, so CJK/emoji/combining sequences count as MacDown 2's other
    /// user-facing text positions already do.
    public func column(atUTF16Offset offset: Int, onLine lineNumber: Int, in text: NSString) -> Int {
        let lineStart = lineNumber >= 1 && lineNumber <= lineCount ? lineStartOffsets[lineNumber - 1] : 0
        let clampedOffset = max(lineStart, min(offset, utf16Length))
        guard clampedOffset > lineStart else { return 1 }
        let range = NSRange(location: lineStart, length: clampedOffset - lineStart)
        let substring = text.substring(with: range)
        return substring.count + 1
    }

    /// UTF-16 offset for a 1-based (line, column) pair — the inverse of
    /// `column(atUTF16Offset:onLine:in:)`. `column` is a 1-based character
    /// (grapheme-cluster) count, matching that method's convention: column 1
    /// is the line's own start. Powers Go to Line/Column.
    ///
    /// Out-of-range `line` clamps to `1...lineCount`; out-of-range `column`
    /// (below 1, or beyond the line's actual length) clamps to the line's
    /// start or end respectively — it never advances into or past the line's
    /// terminator, matching this type's clamping convention throughout.
    public func utf16Offset(forLine line: Int, column: Int, in text: NSString) -> Int {
        let clampedLine = min(max(1, line), lineCount)
        let lineStart = lineStartOffsets[clampedLine - 1]
        guard column > 1 else { return lineStart }

        let lineContent = text.substring(with: utf16Range(ofLine: clampedLine, in: text))
        var remaining = column - 1
        var utf16Advance = 0
        for character in lineContent {
            guard remaining > 0 else { break }
            utf16Advance += character.utf16.count
            remaining -= 1
        }
        return lineStart + utf16Advance
    }

    /// Undo and Redo rebuild synchronously against TextKit's backing string.
    /// Read it in chunks instead of calling through Foundation once per unit.
    /// Append a start after CR immediately, then advance it if LF follows,
    /// even when that LF is in the next chunk.
    private static func fullScan(_ text: NSString, length: Int) -> [Int] {
        var offsets = [0]
        var buffer = [unichar](repeating: 0, count: chunkCapacity)
        var followsCR = false
        var start = 0
        while start < length {
            let count = min(chunkCapacity, length - start)
            text.getCharacters(&buffer, range: NSRange(location: start, length: count))
            // Advancing a range iterator for each unit is costly in Debug builds.
            // Borrow the fixed-size buffer only for this read. The final
            // chunk may have filled fewer than chunkCapacity units.
            buffer.withUnsafeBufferPointer { units in
                var index = 0
                while index < count {
                    let unit = units[index]
                    if unit == 0x0A, followsCR {
                        offsets[offsets.count - 1] = start + index + 1
                    } else if unit == 0x0A || unit == 0x0D {
                        offsets.append(start + index + 1)
                    }
                    followsCR = unit == 0x0D
                    index += 1
                }
            }
            start += count
        }
        return offsets
    }

    /// Scans `[start, end)` of `text` for LF/CRLF/CR line starts, returning
    /// them (including `firstLineStart` itself) plus the scanned length.
    /// Used by both the small-document `init` (`start == 0`) and the
    /// incremental rescan window.
    private static func scan(_ text: NSString, from start: Int, to end: Int, firstLineStart: Int) -> ([Int], Int) {
        var offsets = [firstLineStart]
        var index = start
        while index < end {
            let unit = text.character(at: index)
            if unit == 0x0A { // \n
                offsets.append(index + 1)
            } else if unit == 0x0D { // \r
                if index + 1 < text.length, text.character(at: index + 1) == 0x0A {
                    offsets.append(index + 2)
                    index += 1
                } else {
                    offsets.append(index + 1)
                }
            }
            index += 1
        }
        return (offsets, end - start)
    }
}
