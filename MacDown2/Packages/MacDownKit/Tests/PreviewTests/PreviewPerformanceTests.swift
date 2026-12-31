import Foundation
import MarkdownEngine
import Observation
import Preview
import Testing

/// E07's model boundary is the parsed document plus its actual source slices.
/// A successful model measurement says nothing about subsequent screen paint.
@MainActor
struct PreviewPerformanceTests {
    @Test func pipelineWithinBudget() async throws {
        let source = mixedMarkdown()
        try #require(source.utf8.count == 1_000_022 && source.utf16.count == 1_000_022)
        let store = MarkdownParseStore(debounce: .milliseconds(100))
        let session = store.session(for: "mixed")
        let first = await session.parseNow(source)
        let document = try #require(first)
        let before = PreviewBlock.blocks(from: document, text: source)
        try #require(before.count == 26814 && document.headings.count == 3831)
        var text = source
        text.insert("x", at: text.index(text.startIndex, offsetBy: 3))
        let start = ContinuousClock.now
        session.textDidChange(text)
        while session.isParsing {
            await withCheckedContinuation { done in
                withObservationTracking {
                    _ = session.isParsing
                } onChange: {
                    done.resume()
                }
            }
        }
        let published = ContinuousClock.now
        guard let current = session.document, let pairedText = session.publishedText else {
            Issue.record("Missing Markdown publication")
            return
        }
        let blocks = PreviewBlock.blocks(from: current, text: pairedText)
        let finished = ContinuousClock.now
        print("Mixed Markdown edit: publication \(published - start), model \(finished - start)")
        #expect(published - start >= .milliseconds(100))
        #if DEBUG
            #expect(finished - start < .seconds(10))
        #else
            #expect(finished - start <= .milliseconds(150))
        #endif
        #expect(current.revision == document.revision + 1)
        #expect(current.isBound(to: text))
        #expect(pairedText.utf8.elementsEqual(text.utf8))
        try #require(before.count == blocks.count)
        #expect(before[0].id != blocks[0].id)
        #expect(blocks[0].source.hasPrefix("# Hxeading"))
        let stable = zip(before.dropFirst(), blocks.dropFirst()).allSatisfy { $0.id == $1.id }
        #expect(stable)
        let anchored = blocks.allSatisfy { $0.sourceAnchor?.sourceSHA256 == current.sourceSHA256 }
        #expect(anchored)
    }

    /// The same heading, paragraph, list, quote, code and table sequence as
    /// MarkdownEngineTests.Fixtures. Do not pad the corpus with an inert suffix.
    private func mixedMarkdown() -> String {
        let targetByteCount = 1_000_000
        let paragraph = "The quick brown fox jumps over the lazy dog.\n\n"

        var result = ""
        result.reserveCapacity(targetByteCount)

        var index = 0
        repeat {
            switch index % 6 {
            case 0:
                result += "# Heading \(index)\n\n"
                result += paragraph
            case 1:
                result += "- List item \(index)-a\n"
                result += "- List item \(index)-b\n\n"
            case 2:
                result += "> A blockquote that spans a few words.\n\n"
            case 3:
                result += "```swift\nlet x = \(index)\nlet y = x + 1\n```\n\n"
            case 4:
                result += "| A | B |\n|---|---|\n| 1 | 2 |\n\n"
            default:
                result += paragraph
            }

            index += 1
        } while result.utf8.count < targetByteCount

        return result
    }
}
