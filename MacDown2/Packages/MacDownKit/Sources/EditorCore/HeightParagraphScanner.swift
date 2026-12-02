import Foundation

/// Original UTF-16 paragraph coordinates, read in bounded chunks rather
/// than one Objective-C character lookup per unit. Other line breaks belong to
/// the wrap estimator, not this paragraph boundary contract.
enum HeightParagraphScanner {
    static let chunkCapacity = 16384

    static func forEach(in string: NSString, _ body: (NSRange) -> Void) {
        scan(in: string) { range, _, _ in body(range) }
    }

    /// The optional buffer borrows a complete paragraph for this call only.
    /// Paragraphs that cross a chunk boundary supply their range alone.
    static func withParagraphs(
        in string: NSString,
        _ body: (NSRange, UnsafeBufferPointer<unichar>?) -> Void
    ) {
        scan(in: string) { range, units, offset in
            let borrowed = units.flatMap {
                range.location >= offset
                    ? UnsafeBufferPointer(start: $0 + (range.location - offset), count: range.length)
                    : nil
            }
            body(range, borrowed)
        }
    }

    private static func scan(
        in string: NSString,
        _ body: (NSRange, UnsafePointer<unichar>?, Int) -> Void
    ) {
        let length = string.length
        guard length > 0 else {
            body(NSRange(location: 0, length: 0), nil, 0)
            return
        }
        var buffer = [unichar](repeating: 0, count: min(length, chunkCapacity))
        var start = 0
        var offset = 0
        var followsCR = false
        while offset < length {
            let count = min(buffer.count, length - offset)
            buffer.withUnsafeMutableBufferPointer { storage in
                guard let units = storage.baseAddress else { return }
                string.getCharacters(units, range: NSRange(location: offset, length: count))
                var local = 0
                while local < count {
                    let index = offset + local
                    let unit = units[local]
                    local += 1
                    if followsCR {
                        followsCR = false
                        if unit == 0x0A {
                            start = index + 1
                            continue
                        }
                    }
                    if unit == 0x0A || unit == 0x0D || unit == 0x2029 {
                        body(NSRange(location: start, length: index - start), units, offset)
                        start = index + 1
                        followsCR = unit == 0x0D
                    }
                }
                if offset + count == length {
                    body(NSRange(location: start, length: length - start), units, offset)
                }
            }
            offset += count
        }
    }
}
