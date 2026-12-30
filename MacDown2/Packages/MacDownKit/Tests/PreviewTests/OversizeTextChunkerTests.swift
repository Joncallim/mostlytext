import Foundation
@testable import Preview
import Testing

@Suite("OversizeTextChunker")
struct OversizeTextChunkerTests {
    @Test func measuredEndingUsesDisplayedLengthEvenAfterAnOmission() {
        let limit = OversizeTextChunker.defaultMaxUTF16Length
        let full = String(repeating: "f", count: limit)
        let compact = String(repeating: "𝄞", count: limit / 2)
        #expect(OversizeTextChunker.measuredStart(in: []) == 0)
        #expect(OversizeTextChunker.measuredStart(in: [full]) == 0)
        #expect(OversizeTextChunker.measuredStart(in: [full, full]) == 0)
        #expect(OversizeTextChunker.measuredStart(in: [full, full, full]) == 1)
        #expect(OversizeTextChunker.measuredStart(in: [full, compact, "tail"]) == 1)

        let paragraph = String(repeating: "ordinary paragraph\n", count: 12 * 862 - 1)
        let grapheme = "e" + String(repeating: "\u{0301}", count: limit)
        let source = "Amber basket\n" + paragraph + "Copper garden\n" + grapheme + "\nSilver meadow"
        let pieces = OversizeTextChunker.displayChunks(source, locale: Locale(identifier: "en"))
        let split = OversizeTextChunker.measuredStart(in: pieces)
        let suffix = pieces[split...]
        #expect(split == 11)
        #expect(suffix.count == 4)
        #expect(suffix.first?.hasSuffix("ordinary paragraph") == true)
        #expect(suffix.contains("Copper garden"))
        #expect(suffix.last == "\nSilver meadow")
        let length = suffix.reduce(0) { $0 + $1.utf16.count }
        #expect(length >= limit && length <= 2 * limit)
    }

    @Test func aCharacterFillingAnEntirePieceStillNeedsItsPrecedingContext() {
        let limit = OversizeTextChunker.defaultMaxUTF16Length
        let full = String(repeating: "a", count: limit)
        let single = "e" + String(repeating: "\u{0301}", count: limit - 1)
        #expect(single.count == 1)
        #expect(single.utf16.count == limit)
        for count in [1, 2, 4] {
            let compact = Array(repeating: single, count: count)
            let pieces = [full, full, "previous line"] + compact + ["last line"]
            #expect(OversizeTextChunker.measuredStart(in: pieces) == 1)
        }
    }

    @Test func emptySourceHasNoPhantomText() {
        #expect(OversizeTextChunker.chunks("").isEmpty)
    }

    @Test func preservesNewlineBoundariesWhenTheyFit() {
        let source = String(repeating: "line\n", count: 200) + "tail"
        let chunks = OversizeTextChunker.chunks(source, maxUTF16Length: 32)

        #expect(chunks.joined() == source)
        #expect(chunks.dropLast().allSatisfy { $0.hasSuffix("\n") })
        #expect(chunks.allSatisfy { $0.utf16.count <= 32 })
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func preservesAllLineEndingForms(_ lineEnding: String) {
        let source = String(repeating: "alpha\(lineEnding)", count: 80) + "omega"
        let chunks = OversizeTextChunker.chunks(source, maxUTF16Length: 24)

        #expect(chunks.joined() == source)
        #expect(chunks.allSatisfy { $0.utf16.count <= 24 })
        // A CRLF must remain one grapheme cluster and therefore cannot be
        // separated across two fallback Text views.
        if lineEnding == "\r\n" {
            #expect(chunks.dropLast().allSatisfy { !$0.hasSuffix("\r") })
        }
    }

    @Test func splitsAPathologicalLongLineOnlyAtGraphemeBoundaries() {
        let source = String(repeating: "🙂é界", count: 20000)
        let chunks = OversizeTextChunker.chunks(source, maxUTF16Length: 257)

        #expect(chunks.count > 1)
        #expect(chunks.joined() == source)
        #expect(chunks.allSatisfy { $0.utf16.count <= 257 })
        #expect(chunks.allSatisfy { !$0.hasSuffix("\u{301}") })
    }

    @Test(arguments: [64, 128, 256, 512])
    func boundsThe64Through512KiBLadder(_ kibibytes: Int) {
        let source = String(repeating: "0123456789abcdef\n", count: (kibibytes * 1024) / 17 + 1)
        let chunks = OversizeTextChunker.chunks(source, maxUTF16Length: 16 * 1024)

        #expect(source.utf8.count >= kibibytes * 1024)
        #expect(chunks.count > 1)
        #expect(chunks.joined() == source)
        #expect(chunks.allSatisfy { $0.utf16.count <= 16 * 1024 })
    }

    @Test func displayChunksDoNotAddBoundaryLineBreaks() {
        let source = String(repeating: "line\n", count: 80) + "tail"
        let chunks = OversizeTextChunker.displayChunks(source, maxUTF16Length: 24)

        #expect(chunks.count > 1)
        #expect(chunks.dropLast().allSatisfy { !$0.hasSuffix("\n") && !$0.hasSuffix("\r") })
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func removesOnlyTheBoundaryLineEnding(_ ending: String) {
        let source = "ab\(ending)cd\(ending)"
        let limit = 2 + ending.utf16.count

        #expect(OversizeTextChunker.displayChunks(source, maxUTF16Length: limit) == ["ab", "cd\(ending)"])
        #expect(Array(OversizeTextChunker.chunks(source, maxUTF16Length: limit).joined().utf8) == Array(source.utf8))
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func preservesUnicodeImmediatelyBeforeTheBoundary(_ ending: String) {
        let source = "e\u{301}\(ending)🙂\(ending)"
        let display = OversizeTextChunker.displayChunks(source, maxUTF16Length: 2 + ending.utf16.count)

        #expect(display == ["e\u{301}", "🙂\(ending)"])
        #expect(Array(display[0].utf8) == Array("e\u{301}".utf8))
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func preservesBlankLinesAndTheFinalChunk(_ ending: String) {
        #expect(OversizeTextChunker.displayChunks("\(ending)\(ending)tail", maxUTF16Length: 4) == [ending, "tail"])
        #expect(OversizeTextChunker.displayChunks("\(ending)last", maxUTF16Length: 4) == ["\u{200B}", "last"])
        #expect(OversizeTextChunker.displayChunks("last\(ending)") == ["last\(ending)"])
        #expect(OversizeTextChunker.displayChunks(ending) == [ending])
        #expect(OversizeTextChunker.displayChunks("tail") == ["tail"])
        #expect(OversizeTextChunker.displayChunks("").isEmpty)
    }

    @Test func anIndivisibleOversizedGraphemeHasAnExplicitBoundedDisplayFallback() {
        let grapheme = "a" + String(repeating: "\u{301}", count: 40000)
        let source = "prefix\n" + grapheme + "\nsuffix"
        let english = Locale(identifier: "en")
        let display = OversizeTextChunker.displayChunks(source, locale: english)

        #expect(grapheme.count == 1)
        #expect(display.allSatisfy { $0.utf16.count <= OversizeTextChunker.defaultMaxUTF16Length })
        #expect(display.contains("[Preview omitted one oversized grapheme]"))
        #expect(!display.contains { $0.contains("\u{301}") })
        #expect(Array(OversizeTextChunker.chunks(source).joined().utf8) == Array(source.utf8))
        let tinyDisplay = OversizeTextChunker.displayChunks(grapheme, maxUTF16Length: 7, locale: english)
        #expect(tinyDisplay.allSatisfy { $0.utf16.count <= 7 })
        #expect(tinyDisplay.joined() == "[Preview omitted one oversized grapheme]")
    }

    @Test func onlyTheGeneratedOmissionUsesTheViewLanguage() throws {
        // SwiftPM copies the source catalog. Compile it as Xcode does for
        // the app so this tests real lookups in a multilingual bundle.
        let catalog = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Preview/Resources/Localizable.xcstrings")
        let bundleURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Preview-\(UUID().uuidString).bundle", isDirectory: true)
        let resources = bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bundleURL) }
        let compiler = Process()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        compiler.arguments = ["xcstringstool", "compile", catalog.path, "--output-directory", resources.path]
        try compiler.run()
        compiler.waitUntilExit()
        try #require(compiler.terminationStatus == 0)
        let bundle = try #require(Bundle(url: bundleURL))

        let authored = "[Preview omitted one oversized grapheme]"
        let long = "x" + String(repeating: "\u{034F}", count: 17000)
        let source = authored + "\r\n" + long + "e\u{301}"
        for (language, message) in [
            ("en-US", authored),
            ("fr-CA", "[Caractère trop long pour l’aperçu]"),
            ("ja-JP", "[長すぎる文字をプレビューで省略しました]"),
            ("pl-PL", "[Zbyt długi znak pominięto w podglądzie]"),
        ] {
            let locale = Locale(identifier: language)
            let display = OversizeTextChunker.displayChunks(source, locale: locale, bundle: bundle)
            #expect(display == [authored, message, "e\u{301}"])
            #expect(display.last?.utf8.elementsEqual("e\u{301}".utf8) == true)
            let tiny = OversizeTextChunker.displayChunks(long, maxUTF16Length: 7, locale: locale, bundle: bundle)
            #expect(tiny.allSatisfy { $0.utf16.count <= 7 })
            #expect(tiny.joined() == message)
        }
        #expect(OversizeTextChunker.chunks(source).joined().utf8.elementsEqual(source.utf8))
    }
}
