import Foundation
@testable import JSONSupport
import Testing

@Suite("JSON string scanning")
struct JSONStringScanningTests {
    @Test func preservesExactKeyAndValueAcrossLiteralAndEscapedText() {
        let segment = "\u{FEFF}a\u{301}😀🌊\u{2028}\u{FFFF}"
        let key = segment + #"\u0022"# + segment
        let literal = String(repeating: segment, count: 200)
        let value = literal + #"\uD83D\uDE00\/\\\u0065\u0301\n"# + segment
        let text = "{\r\n \"\(key)\":\"\(value)\"\r\n}"
        guard case let .valid(root) = JSONParser.parse(text),
              case let .object(members) = root.value,
              let member = members.first,
              case let .string(actual) = member.value.value else {
            Issue.record("Expected an object containing a string member")
            return
        }
        #expect(members.count == 1)
        #expect(member.key.utf8.elementsEqual((segment + "\"" + segment).utf8))
        let expected = literal + "😀/\\e\u{301}\n" + segment
        #expect(actual.utf8.elementsEqual(expected.utf8))
        let range = 4 ..< (6 + key.utf16.count)
        #expect(member.keyRange == range)
        let start = range.upperBound + 1
        #expect(member.value.sourceRange == start ..< (start + value.utf16.count + 2))
        #expect(member.value.lineRange == 2 ... 2)
    }

    @Test func stopsAtFirstBadUnitWithoutReplacingItsValue() {
        // Swift strings cannot carry unpaired surrogates. Exercise the scanner directly.
        let prefix = Array("\"😄a\u{301}\\nxy".utf16)
        let tails: [[UInt16]] = [
            [0xD800], [0xDBFF, 0x22], [0xDC00, 0x22], [0xDFFF, 0xD800],
            [0xD800, 0x5C, 0x6E], [0xD800, 0xD800, 0xDC00], [0, 0x22], [0x1F, 0x22],
        ]
        for tail in tails {
            var scanner = JSONScanner(units: prefix + tail)
            guard case let .failed(error) = scanner.parseStringRaw() else {
                Issue.record("Accepted invalid UTF-16 or a control character")
                continue
            }
            #expect(error.range == prefix.count ..< (prefix.count + 1))
            #expect(scanner.position == prefix.count)
        }
    }

    @Test func diagnosesAfterMultibyteRunsAndAtEndOfInput() {
        let prefix = "\r\n\t\"" + String(repeating: "雪e\u{301}🙂", count: 257)
        for (suffix, offset) in [("\t\"", prefix.utf16.count), (#"\z""#, prefix.utf16.count + 1), ("", 3)] {
            guard case let .invalid(error) = JSONParser.parse(prefix + suffix) else {
                Issue.record("Missing diagnostic")
                continue
            }
            #expect(error.range == offset ..< (offset + 1))
            #expect(error.line == 2)
            #expect(error.column == offset - 1)
        }
    }
}
