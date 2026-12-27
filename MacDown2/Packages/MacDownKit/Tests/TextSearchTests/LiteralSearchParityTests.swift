import Foundation
import Testing
import TextSearch

struct LiteralSearchParityTests {
    @Test func cancelledLiteralSearchNeverReturnsSuccess() async {
        let cancellation = await Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try TextSearchEngine.matches(
                    in: String(repeating: "hit ", count: 100_000), query: "hit", options: SearchOptions()
                )
                return false
            } catch SearchQueryError.cancelled { return true } catch { return false }
        }.value
        #expect(cancellation)
    }

    @Test func literalSearchMatchesOriginalFoundationRanges() throws {
        let cases = [
            "👩🏽‍🔧🇸🇬x \r\n ñ ß ss ẞ Əİi Iı ſs KK Å A\u{30A} Å",
            "\u{301} café cafe\u{301} e\u{301}\u{302}\u{0300} ΑΒΓ Σσς",
            "ABCD abababa\0\r\n \u{2028}↵\n\u{FE0F} 株式会社 ㍿ 𝄞",
            String(repeating: "Ab中a z\r\n", count: 2100),
        ]
        let queries = [
            "a", "A", "abc", "Å", "Å", "e", "É", "e\u{301}", "\u{301}", "s", "ß", "ss", "i",
            "I", "k", "σ", "👩", "🏽", "🇸🇬", "\n", "\r", "\r\n", "\0", "aba", "㍿", "𝄞", " z",
        ]
        for value in cases {
            let reference = value as NSString
            for query in queries {
                for sensitive in [false, true] {
                    let flags: NSString.CompareOptions = sensitive ? [.literal] : [.literal, .caseInsensitive]
                    var expected: [NSRange] = []
                    var start = 0
                    while start < reference.length {
                        let range = NSRange(location: start, length: reference.length - start)
                        let hit = reference.range(of: query, options: flags, range: range)
                        if hit.location == NSNotFound {
                            break
                        }
                        expected.append(hit)
                        start = hit.location + max(1, hit.length)
                    }
                    let options = SearchOptions(isCaseSensitive: sensitive)
                    let actual = try TextSearchEngine.matches(in: value, query: query, options: options)
                    #expect(actual.map(\.range) == expected)
                    let capped = try TextSearchEngine.matches(in: value, query: query, options: options, matchLimit: 3)
                    #expect(capped.map(\.range) == Array(expected.prefix(3)))
                }
            }
        }
    }
}
