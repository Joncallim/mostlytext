import Foundation

/// Exact original-source facts exported by the sole Markdown parser, never an AST.
public struct MarkdownSourceFacts: Sendable, Equatable {
    public let sourceSHA256: String
    public let inlineRegions: [Range<Int>]
    public let literalRanges: [Range<Int>]
    public let continuationPrefixes: [Range<Int>]
    public let links: [MarkdownSourceLink]
    public let referenceDefinitions: [MarkdownReferenceDefinition]
    public let images: [MarkdownSourceImage]

    init(sourceSHA256: String, inlineRegions: [Range<Int>], literalRanges: [Range<Int>],
         continuationPrefixes: [Range<Int>], links: [MarkdownSourceLink],
         referenceDefinitions: [MarkdownReferenceDefinition] = [], images: [MarkdownSourceImage] = []) {
        self.sourceSHA256 = sourceSHA256
        self.inlineRegions = inlineRegions
        self.literalRanges = literalRanges
        self.continuationPrefixes = continuationPrefixes
        self.links = links
        self.referenceDefinitions = referenceDefinitions
        self.images = images
    }
}

/// Actual parser-consumed logical syntax and its proven original link/image uses.
public struct MarkdownReferenceDefinition: Sendable, Equatable {
    public let source: String
    public let useRanges: [Range<Int>]

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.useRanges == rhs.useRanges && lhs.source.utf8.elementsEqual(rhs.source.utf8)
    }
}

/// Original image syntax remains opaque to math, while its resolved resource target is source-owned.
public struct MarkdownSourceImage: Sendable, Equatable {
    public let fullRange: Range<Int>
    public let source: String?
    public let title: String?
}

struct MarkdownSourceReferenceDefinition {
    let source: String
    let useRanges: [Range<MarkdownSourcePoint>]
}

public struct MarkdownSourceLink: Sendable, Equatable {
    public let fullRange: Range<Int>
    public let labelRange: Range<Int>?
    public let destination: String?
    public let title: String?
    /// Original, undecoded key for a full, collapsed or shortcut reference.
    /// Nil for an inline destination or angle-bracket autolink.
    public let referenceKey: String?
}

/// Parser coordinates count one-based UTF-8 byte columns, not UTF-16 or graphemes.
struct MarkdownSourcePoint: Sendable, Hashable, Comparable {
    let line: Int
    let column: Int

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.line == rhs.line ? lhs.column < rhs.column : lhs.line < rhs.line
    }
}

struct MarkdownSourceNode {
    enum Kind {
        case container, inline, lineBreak, literal, opaque, other
        case link(destination: String?, title: String?)
        case image(source: String?, title: String?)
    }

    let kind: Kind
    let range: Range<MarkdownSourcePoint>?
}

/// Resolves only requested scalar boundaries. ASCII coordinates use the
/// existing line index. Other inputs walk the original UTF-8 scalars.
enum MarkdownSourceCoordinates {
    static func resolve(
        _ points: Set<MarkdownSourcePoint>, in source: String, sourceMap: SourceMap
    ) -> [MarkdownSourcePoint: Int]? {
        if points.isEmpty {
            return [:]
        }
        // Each non-ASCII scalar requires more UTF-8 bytes than UTF-16 units.
        // Equal lengths mean every column can be read from the existing map.
        if source.utf8.count == sourceMap.utf16Length {
            return resolveASCII(points, using: sourceMap)
        }
        let ordered = points.sorted()
        var input = source
        return input.withUTF8 { bytes in
            var result: [MarkdownSourcePoint: Int] = [:]
            result.reserveCapacity(ordered.count)
            var request = 0
            var point = ordered[0]
            var byteIndex = 0
            var line = 1
            var column = 1
            var offset = 0

            while true {
                if point.line < line || (point.line == line && point.column < column) {
                    return nil
                }
                if point.line == line, point.column == column {
                    result[point] = offset
                    request += 1
                    if request == ordered.count {
                        return result
                    }
                    point = ordered[request]
                }
                guard byteIndex < bytes.count else { return nil }
                let byte = bytes[byteIndex]
                if byte == 13 || byte == 10 {
                    let isCRLF = byte == 13 && byteIndex + 1 < bytes.count && bytes[byteIndex + 1] == 10
                    let width = isCRLF ? 2 : 1
                    byteIndex += width
                    offset += width
                    line += 1
                    column = 1
                } else {
                    // Swift strings supply valid UTF-8. Advance over a whole scalar
                    // and count a surrogate pair only for a four-byte sequence.
                    // Multibyte scalars encode their width in the leading one bits.
                    let width = byte < 0x80 ? 1 : (~byte).leadingZeroBitCount
                    byteIndex += width
                    column += width
                    offset += width == 4 ? 2 : 1
                }
            }
        }
    }

    private static func resolveASCII(
        _ points: Set<MarkdownSourcePoint>, using sourceMap: SourceMap
    ) -> [MarkdownSourcePoint: Int]? {
        var result: [MarkdownSourcePoint: Int] = [:]
        result.reserveCapacity(points.count)
        for point in points {
            guard point.line > 0, point.line <= sourceMap.lineCount, point.column > 0 else { return nil }
            let line = sourceMap.utf16Range(ofLines: point.line ... point.line)
            let columnOffset = point.column - 1
            guard columnOffset <= line.length else { return nil }
            result[point] = line.location + columnOffset
        }
        return result
    }
}
