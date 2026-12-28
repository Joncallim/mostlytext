import Foundation
@testable import Highlighting
import SwiftTreeSitter
import SwiftTreeSitterLayer
import Testing

/// Parser-only proof for a conservative pre-edit window selector. Timings
/// separate candidate selection/window parsing from the full oracle, but omit
/// editor mutation and capture comparison. They are not typing latency.
/// This neither changes Neon's parser nor claims general Markdown edit parity.
@Suite("Markdown pre-edit window feasibility", .serialized)
@MainActor
struct MarkdownPreEditWindowProbeTests {
    private static let documentBytes = 1_048_576
    private static let windowLimit = 65536

    private struct Document {
        let island: String
        var atStart = false
        let edits: [Edit]
    }

    private struct Edit {
        let name: String
        let needle: String
        let replacement: String
        let expectedCandidate: Bool
        /// A UTF-16 offset inside `needle`; nil replaces the whole needle.
        var insertionOffset: Int?

        func range(in source: NSString) throws -> NSRange {
            let match = source.range(of: needle)
            try #require(match.location != NSNotFound)
            guard let insertionOffset else { return match }
            try #require((0 ... match.length).contains(insertionOffset))
            return NSRange(location: match.location + insertionOffset, length: 0)
        }
    }

    private enum Decision {
        case candidate(NSRange)
        case refused(String)
    }

    private struct Capture: Equatable, Comparable {
        let name: String
        let location: Int
        let length: Int

        static func < (lhs: Self, rhs: Self) -> Bool {
            if lhs.location != rhs.location {
                return lhs.location < rhs.location
            }
            if lhs.length != rhs.length {
                return lhs.length < rhs.length
            }
            return lhs.name < rhs.name
        }
    }

    private struct Comparison {
        let edited: String
        let excerpt: String
        let window: NSRange
        let visible: NSRange
        let name: String
    }

    @Test(.timeLimit(.minutes(3)))
    func preEditPlainParagraphWindowRefusesStructuralEdits() throws {
        let registry = GrammarRegistry()
        let root = try #require(registry.configuration(for: "markdown"))
        let inline = try #require(registry.configuration(for: "markdown_inline"))
        // Edits on identical input can read the same immutable root. Each
        // accepted edit still gets a new local parse and a new full oracle.
        for document in Self.documents {
            let original = fixture(document)
            #expect(original.utf8.count == Self.documentBytes)
            let source = original as NSString
            let before = try layer(original, root: root, registry: registry)
            let oldRoot = try #require(before.snapshot()?.rootSnapshot.tree.rootNode)
            for specimen in document.edits {
                let edit = try specimen.range(in: source)
                let start = max(0, edit.location - 64)
                let oldVisible = NSRange(location: start, length: min(source.length - start, edit.length + 192))
                let selectionStart = ContinuousClock().now
                let decision = try selectWindow(source: source, edit: edit, replacement: specimen.replacement,
                                                visible: oldVisible, root: oldRoot)
                let selectionDuration = ContinuousClock().now - selectionStart
                guard case let .candidate(window) = decision else {
                    if case let .refused(reason) = decision {
                        print("PREEDIT_WINDOW case=\(specimen.name) outcome=refused reason=\(reason) " +
                            "selection=\(selectionDuration)")
                    }
                    #expect(!specimen.expectedCandidate, "\(specimen.name) refused a candidate")
                    continue
                }
                #expect(specimen.expectedCandidate, "\(specimen.name) admitted structural context")
                guard specimen.expectedCandidate else { continue }

                let edited = source.replacingCharacters(in: edit, with: specimen.replacement)
                let visible = NSRange(
                    location: start,
                    length: min((edited as NSString).length - start, (specimen.replacement as NSString).length + 192)
                )
                let windowStart = ContinuousClock().now
                let excerpt = (edited as NSString).substring(with: window)
                let local = try layer(excerpt, root: root, registry: registry)
                let windowDuration = ContinuousClock().now - windowStart
                let oracleStart = ContinuousClock().now
                let whole = try layer(edited, root: root, registry: registry)
                let oracleDuration = ContinuousClock().now - oracleStart
                try compare(whole: whole, local: local, inline: inline,
                            context: Comparison(edited: edited, excerpt: excerpt, window: window,
                                                visible: visible, name: specimen.name))
                print("PREEDIT_WINDOW_COST case=\(specimen.name) selection=\(selectionDuration) " +
                    "windowParse=\(windowDuration) fullOracle=\(oracleDuration)")
            }
        }
    }

    /// Only interior alphanumeric substitutions or a single-character word
    /// insertion in a punctuation-free, single-line paragraph are candidates.
    /// A pre-edit root tree supplies the visible root children; the post-edit
    /// full tree is not consulted here.
    private func selectWindow(
        source: NSString, edit: NSRange, replacement: String, visible: NSRange, root: Node
    ) throws -> Decision {
        let old = source.substring(with: edit)
        let word = CharacterSet.alphanumerics
        guard !replacement.isEmpty,
              edit.length == 0 || old.unicodeScalars.allSatisfy(word.contains),
              replacement.unicodeScalars.allSatisfy(word.contains)
        else { return .refused("structural-or-empty-edit") }
        if edit.length == 0 {
            guard replacement.unicodeScalars.count == 1,
                  edit.location > 0, edit.location < source.length,
                  let before = UnicodeScalar(Int(source.character(at: edit.location - 1))),
                  let after = UnicodeScalar(Int(source.character(at: edit.location))),
                  word.contains(before), word.contains(after)
            else { return .refused("not-interior-word-insert") }
        }
        // A zero-length insertion does not intersect any node. Probe the
        // original code unit after the caret, guarded as an interior word.
        let preEditProbe = NSRange(location: edit.location, length: max(1, edit.length))
        let editedNodes = try rootChildren(overlapping: preEditProbe, in: root)
        guard editedNodes.count == 1, let section = editedNodes.first,
              section.nodeType == "section", !section.hasError
        else { return .refused("not-one-clean-section") }
        let paragraphs = (0 ..< section.childCount).compactMap { section.child(at: $0) }
            .filter { $0.nodeType == "paragraph" && NSIntersectionRange($0.range, preEditProbe).length > 0 }
        guard paragraphs.count == 1, let node = paragraphs.first, !node.hasError,
              edit.location > node.range.location,
              NSMaxRange(edit) < NSMaxRange(node.range)
        else { return .refused("not-interior-plain-paragraph") }
        guard node.range.length <= Self.windowLimit else { return .refused("paragraph-unbounded") }
        let paragraph = source.substring(with: node.range)
        let content = paragraph.hasSuffix("\n") ? String(paragraph.dropLast()) : paragraph
        guard content.unicodeScalars.allSatisfy({ word.contains($0) || $0 == " " || $0 == "\t" })
        else { return .refused("paragraph-has-structure") }
        let selected = try rootChildren(overlapping: visible, in: root)
        guard !selected.isEmpty else { return .refused("no-visible-root") }
        let lower = selected.map(\.range.location).min() ?? 0
        let upper = selected.map { NSMaxRange($0.range) }.max() ?? 0
        let delta = (replacement as NSString).length - edit.length
        let length = upper - lower + delta
        guard lower <= edit.location, NSMaxRange(edit) <= upper,
              length > 0, length <= Self.windowLimit,
              lower >= 0, lower + length <= source.length + delta
        else { return .refused("window-unbounded-or-incomplete") }
        return .candidate(NSRange(location: lower, length: length))
    }

    private func compare(
        whole: LanguageLayer, local: LanguageLayer, inline: LanguageConfiguration, context: Comparison
    ) throws {
        let full = try #require(whole.snapshot())
        let slice = try #require(local.snapshot())
        let localVisible = NSRange(location: context.visible.location - context.window.location,
                                   length: context.visible.length)
        let rootFull = try captures(full.rootSnapshot.highlights(
            in: context.visible, provider: context.edited.predicateTextProvider
        ), offset: 0, clip: context.visible)
        let rootLocal = try captures(slice.rootSnapshot.highlights(in: localVisible,
                                                                   provider: context.excerpt.predicateTextProvider),
                                     offset: context.window.location, clip: context.visible)
        let inlineFull = try inlineCaptures(full, query: inline.queries[.highlights],
                                            region: context.visible, offset: 0, clip: context.visible)
        let inlineLocal = try inlineCaptures(slice, query: inline.queries[.highlights],
                                             region: localVisible, offset: context.window.location,
                                             clip: context.visible)
        let combinedFull = try captures(full.highlights(
            in: context.visible, provider: context.edited.predicateTextProvider
        ), offset: 0, clip: context.visible)
        let combinedLocal = try captures(slice.highlights(
            in: localVisible, provider: context.excerpt.predicateTextProvider
        ), offset: context.window.location, clip: context.visible)
        #expect(rootFull == rootLocal, "\(context.name) root captures differ")
        #expect(inlineFull == inlineLocal, "\(context.name) inline captures differ")
        #expect(combinedFull == combinedLocal, "\(context.name) combined captures differ")
        #expect(!rootFull.isEmpty || !inlineFull.isEmpty || !combinedFull.isEmpty,
                "\(context.name) compared no visible captures")
        print("PREEDIT_WINDOW case=\(context.name) outcome=matched windowUTF16=\(context.window.length) " +
            "captures=\(rootFull.count)/\(inlineFull.count)/\(combinedFull.count)")
    }

    private func inlineCaptures(
        _ snapshot: LanguageLayerTreeSnapshot, query: Query?, region: NSRange,
        offset: Int, clip: NSRange
    ) throws -> [Capture] {
        let tree = try #require(snapshot.sublayerSnapshots.first { $0.rootSnapshot.data.name == "MarkdownInline" }?
            .rootSnapshot.tree)
        let query = try #require(query)
        let node = try #require(tree.rootNode)
        let cursor = query.execute(node: node, in: tree)
        cursor.setRange(region)
        return captures(cursor.highlights(), offset: offset, clip: clip)
    }

    private func captures(_ ranges: [NamedRange], offset: Int, clip: NSRange) -> [Capture] {
        ranges.compactMap { capture in
            let global = NSRange(location: capture.range.location + offset, length: capture.range.length)
            let visible = NSIntersectionRange(global, clip)
            guard visible.length > 0 else { return nil }
            return Capture(name: capture.name, location: visible.location, length: visible.length)
        }.sorted()
    }

    private func rootChildren(overlapping region: NSRange, in root: Node) throws -> [Node] {
        var lower = 0
        var upper = root.childCount
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            let child = try #require(root.child(at: middle))
            if NSMaxRange(child.range) <= region.location {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        var result: [Node] = []
        var index = lower
        while index < root.childCount {
            let child = try #require(root.child(at: index))
            if child.range.location >= NSMaxRange(region) {
                break
            }
            if NSIntersectionRange(child.range, region).length > 0 {
                result.append(child)
            }
            index += 1
        }
        return result
    }

    private func layer(_ text: String, root: LanguageConfiguration, registry: GrammarRegistry) throws -> LanguageLayer {
        let result = try LanguageLayer(languageConfig: root,
                                       configuration: .init(languageProvider: registry.languageProvider))
        _ = result.replaceContent(with: text)
        return result
    }

    private func fixture(_ document: Document) -> String {
        let stable = "# Stable\n\nPlain content between independent headings.\n\n"
        let prefix = document.atStart ? "" : String(repeating: stable, count: 440_000 / stable.utf8.count)
        let base = prefix + document.island
        let remainder = Self.documentBytes - base.utf8.count
        precondition(remainder > 0)
        return base + String(repeating: stable, count: remainder / stable.utf8.count)
            + String(repeating: "x", count: remainder % stable.utf8.count)
    }
}

private extension MarkdownPreEditWindowProbeTests {
    private static let documents: [Document] = [
        .init(island: "# Probe\n\nPlain alphatarget content with context\n\n**bold** tail.\n\n", edits: [
            .init(name: "paragraph-middle", needle: "alphatarget", replacement: "betaword", expectedCandidate: true),
            .init(name: "paragraph-insert-middle", needle: "alphatarget", replacement: "x",
                  expectedCandidate: true, insertionOffset: 5),
            .init(name: "paragraph-insert-at-space", needle: "alphatarget content", replacement: "x",
                  expectedCandidate: false, insertionOffset: 11),
        ]),
        .init(island: "# Probe\n\nPlain alphatarget content with context\n\n**bold** tail.\n\n", atStart: true, edits: [
            .init(name: "paragraph-start", needle: "alphatarget", replacement: "betaword", expectedCandidate: true),
            .init(name: "paragraph-insert-start", needle: "alphatarget", replacement: "x",
                  expectedCandidate: true, insertionOffset: 5),
        ]),
        .init(island: "# Probe\n\nPlain cafétarget content with context\n\n**bold** tail.\n\n", edits: [
            .init(name: "paragraph-unicode", needle: "cafétarget", replacement: "漢字word", expectedCandidate: true),
            .init(name: "paragraph-insert-unicode-context", needle: "cafétarget", replacement: "x",
                  expectedCandidate: true, insertionOffset: 7),
        ]),
        .init(island: "# Probe\n\n```js\nconst target = 'code';\n```\n\n**bold** tail.\n\n", edits: [
            .init(name: "fence-opener", needle: "```js", replacement: "``js", expectedCandidate: false),
        ]),
        .init(island: "# Probe\n\n- LIST_MARKER with **bold**\n  - nested `code`\n\nEnd.\n\n", edits: [
            .init(name: "list-marker", needle: "- LIST_MARKER", replacement: "  LIST_MARKER",
                  expectedCandidate: false),
        ]),
        .init(island: "# Probe\n\nPlain content with context\n\n**bold** tail.\n\n", edits: [
            .init(name: "heading-word", needle: "Probe", replacement: "Other", expectedCandidate: false),
        ]),
        .init(island: "# Probe\n\nPlain alphatarget with **bold** context\n\n", edits: [
            .init(name: "markup-paragraph", needle: "alphatarget", replacement: "betaword",
                  expectedCandidate: false),
        ]),
        .init(island: "# Probe\n\n" + String(repeating: "a", count: 70000) + " alphatarget context\n\n", edits: [
            .init(name: "long-paragraph", needle: "alphatarget", replacement: "betaword", expectedCandidate: false),
        ]),
    ]
}
