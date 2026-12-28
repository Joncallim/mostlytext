import Foundation
@testable import MarkdownEngine
import Testing

struct MarkdownSourceFactsTests {
    private func slice(_ source: String, _ range: Range<Int>) -> String {
        String(decoding: Array(source.utf16)[range], as: UTF16.self)
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func originalUnicodeAndFrontMatterCoordinates(ending: String) async throws {
        let source = ["---", "name: example", "---", "漢😀 before [$x$][]", "", "[$x$]: /target \"title\""]
            .joined(separator: ending)
        let document = try await ParseEngine().parse(source, revision: 7)
        let facts = try #require(document.sourceFacts)
        #expect(facts.sourceSHA256 == document.sourceSHA256)
        let link = try #require(facts.links.first)
        #expect(slice(source, link.fullRange) == "[$x$][]")
        #expect(try slice(source, #require(link.labelRange)) == "$x$")
        #expect(link.referenceKey == "$x$")
        #expect(link.destination == "/target")
        #expect(link.title == "title")
        #expect(facts.inlineRegions.map { slice(source, $0) } == ["漢😀 before [$x$][]"])
        #expect(document.revision == 7)
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func nestedContainerPrefixesKeepExactNewlines(ending: String) async throws {
        let source = "> - before $$x % comment" + ending + ">   +y$$ after"
        let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
        #expect(facts.inlineRegions.map { slice(source, $0) } == ["before $$x % comment" + ending + ">   +y$$ after"])
        #expect(facts.continuationPrefixes.map { slice(source, $0) } == [">   "])
    }

    @Test func literalCodeImagesAndHTMLHaveTheirOwnRanges() async throws {
        let source = "`$literal$` then $x$ and <span title='$attribute$'>$y$</span> ![image $alt$](/img)"
        let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
        #expect(facts.literalRanges.map { slice(source, $0) } == [
            "`$literal$`", "<span title='$attribute$'>", "</span>", "![image $alt$](/img)",
        ])
        #expect(facts.links.isEmpty)
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func codeBlocksAndReferenceDefinitionsAreNotRegions(ending: String) async throws {
        let source = [
            "> - ```tex", ">   $literal$", ">   ```", "", "    $indented$", "",
            "[key]: /$destination$", "", "$real$",
        ].joined(separator: ending)
        let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
        #expect(facts.inlineRegions.map { slice(source, $0) } == ["$real$"])
    }

    @Test func everyTableCellIsAnIndependentRegion() async throws {
        let source = "| A | B |\n|---|---|\n| $x$ | $y$ |"
        let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
        #expect(facts.inlineRegions.map { slice(source, $0) } == ["A", "B", "$x$", "$y$"])
    }

    @Test func preserveReferenceSpellingAndDoNotUseAutolinkHeuristic() async throws {
        let source = "[www.example.com](www.example.com) [**$x$**][] [a \\] $y$][key] [$z$] <https://example.com>\n\n" +
            "[**$x$**]: /first \"title\"\n[key]: /second\n[$z$]: /third"
        let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
        #expect(facts.links.count == 5)
        #expect(facts.links.map(\.referenceKey) == [nil, "**$x$**", "key", "$z$", nil])
        #expect(facts.links.map(\.destination) == [
            "www.example.com",
            "/first",
            "/second",
            "/third",
            "https://example.com",
        ])
        #expect(facts.links.compactMap(\.labelRange).map { slice(source, $0) } == [
            "www.example.com", "**$x$**", "a \\] $y$", "$z$",
        ])
    }

    @Test func bracketsInsideCodeDoNotEndALinkLabel() async throws {
        let source = "[code `]` and $x$](/target)"
        let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
        #expect(try slice(source, #require(facts.links.first?.labelRange)) == "code `]` and $x$")
    }

    @Test func tabsAreByteColumnsAndNotVisualTabStops() async throws {
        let source = ">\t$x$\n\n-\t$y$ and [$z$](/target)"
        let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
        #expect(facts.inlineRegions.map { slice(source, $0) } == ["$x$", "$y$ and [$z$](/target)"])
        #expect(try slice(source, #require(facts.links.first?.labelRange)) == "$z$")
    }

    @Test func asciiCoordinatesResolveLineEndsWithoutSplittingCRLF() throws {
        let point = MarkdownSourcePoint.init
        let source = "a\t\r\n\rB\n"
        let map = SourceMap(text: source)
        let valid: Set = [point(1, 1), point(1, 2), point(1, 3), point(2, 1), point(3, 2), point(4, 1)]
        let offsets = try #require(MarkdownSourceCoordinates.resolve(valid, in: source, sourceMap: map))
        #expect(valid.sorted().compactMap { offsets[$0] } == [0, 1, 2, 4, 6, 7])
        for invalid in [point(0, 1), point(1, 0), point(1, 4), point(2, 2), point(4, 2), point(5, 1)] {
            #expect(MarkdownSourceCoordinates.resolve([invalid], in: source, sourceMap: map) == nil)
        }
    }

    @Test func coordinatesRejectInteriorBytesAndTerminators() throws {
        let point = MarkdownSourcePoint.init
        let source = "漢😀\r\nX\rY\n"
        let valid: Set = [point(1, 1), point(1, 4), point(1, 8), point(2, 1), point(2, 2), point(3, 1), point(4, 1)]
        let map = SourceMap(text: source)
        let offsets = try #require(MarkdownSourceCoordinates.resolve(valid, in: source, sourceMap: map))
        #expect(valid.sorted().compactMap { offsets[$0] } == [0, 1, 3, 5, 6, 7, 9])
        for invalid in [point(0, 1), point(1, 0), point(1, 2), point(1, 5), point(1, 9), point(2, 3), point(5, 1)] {
            #expect(MarkdownSourceCoordinates.resolve([invalid], in: source, sourceMap: map) == nil)
        }
    }

    @Test func asciiProjectionRejectsAnInvalidInteriorRange() throws {
        let text = "a\r\nb\r\nc"
        let source = MarkdownSourceFactProjection.Source(text: text, map: SourceMap(text: text), sha256: "fixture")
        let point = MarkdownSourcePoint.init
        for column in [2, 3] {
            let ranges = [
                point(1, 1) ..< point(1, 2),
                point(2, 1) ..< point(2, column),
                point(3, 1) ..< point(3, 2),
            ]
            let facts = MarkdownSourceFactProjection.project(
                source: source,
                root: 0,
                reversedChildren: { $0 == 0 ? [3, 2, 1] : [] },
                describe: { node in
                    if node == 0 {
                        MarkdownSourceNode(kind: .container, range: nil)
                    } else {
                        MarkdownSourceNode(kind: .inline, range: ranges[node - 1])
                    }
                }
            )
            if column == 2 {
                #expect(try #require(facts).inlineRegions == [0 ..< 7])
            } else {
                #expect(facts == nil)
            }
        }
    }

    @Test func coordinatesCountScalarsInsideAComposedCharacter() throws {
        let point = MarkdownSourcePoint.init
        let source = "é\u{0301}\r\né🐱\r"
        let valid: Set = [point(1, 1), point(1, 3), point(1, 5), point(2, 1), point(2, 3), point(2, 7), point(3, 1)]
        let map = SourceMap(text: source)
        let offsets = try #require(MarkdownSourceCoordinates.resolve(valid, in: source, sourceMap: map))
        #expect(valid.sorted().compactMap { offsets[$0] } == [0, 1, 2, 4, 5, 7, 8])
        for invalid in [point(1, 2), point(1, 4), point(1, 6), point(2, 4)] {
            #expect(MarkdownSourceCoordinates.resolve([invalid], in: source, sourceMap: map) == nil)
        }
    }

    @Test func emptyAndLiteralOnlySourcesProduceBoundEmptyFacts() async throws {
        for source in ["", "```\n$x$\n```", "<div>\n$x$\n</div>"] {
            let document = try await ParseEngine().parse(source, revision: 1)
            let facts = try #require(document.sourceFacts)
            #expect(facts.sourceSHA256 == document.sourceSHA256)
            #expect(facts.inlineRegions.isEmpty)
        }
    }

    @Test func repairedParagraphTableCoordinatesPreserveAllRegions() async throws {
        let source = "before\n| A | B |\n|---|---|\n| $x$ | $y$ |"
        let document = try await ParseEngine().parse(source, revision: 1)
        let facts = try #require(document.sourceFacts)
        #expect(facts.inlineRegions.map { slice(source, $0) } == ["before", "A", "B", "$x$", "$y$"])
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func variableAndLazyContinuationPrefixesUseActualOriginalOffsets(ending: String) async throws {
        let continuations = [
            ("> before", "lazy $x$"), ("> before", ">     $x$"),
            ("- before", "    $x$"), ("> - before", ">      $x$"),
        ]
        for (first, second) in continuations {
            let source = first + ending + second
            let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
            #expect(facts.inlineRegions.map { slice(source, $0) } == ["before" + ending + second])
            let prefix = second == "lazy $x$" ? "" : String(second.prefix { $0 != "$" })
            #expect(facts.continuationPrefixes.map { slice(source, $0) } == (prefix.isEmpty ? [] : [prefix]))
        }
    }

    @Test(arguments: ["\n", "\r\n", "\r"])
    func multilineLinkTitlesKeepExactRangesAndAreNotContainerPrefixes(ending: String) async throws {
        let raw = "[$x$](/target" + ending + ">     \"title\")"
        let source = "> before " + raw + " after $y$"
        let facts = try #require(try await ParseEngine().parse(source, revision: 1).sourceFacts)
        let link = try #require(facts.links.first)
        #expect(slice(source, link.fullRange) == raw)
        #expect(try slice(source, #require(link.labelRange)) == "$x$")
        #expect(link.destination == "/target")
        #expect(link.title == "title")
        #expect(facts.continuationPrefixes.isEmpty)
        #expect(facts.inlineRegions.map { slice(source, $0) } == ["before " + raw + " after $y$"])
    }

    @Test func sanitizedNULCoordinatesAreNotPresentedAsExactOriginalFacts() async throws {
        for source in ["before\u{0} $x$", "\u{0}😀", "é\r\n漢\u{0}"] {
            let document = try await ParseEngine().parse(source, revision: 1)
            #expect(document.sourceFacts == nil)
            #expect(document.body.utf8.elementsEqual(source.utf8))
        }
    }

    @Test func veryDeepStructuresFailClosed() async throws {
        let source = String(repeating: "> ", count: 140) + "$x$"
        let document = try await ParseEngine().parse(source, revision: 1)
        #expect(document.sourceFacts == nil)
        #expect(!document.blocks.isEmpty)
    }
}
