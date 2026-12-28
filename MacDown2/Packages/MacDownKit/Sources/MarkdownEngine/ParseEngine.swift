import Dispatch
import Foundation
@_spi(MostlyText) import Markdown
import Yams

/// The parse owner. An actor so work is serialised and OFF the main thread.
/// The ONLY file that imports Markdown and Yams (D1, D3).
public actor ParseEngine: ParseExecuting {
    private var parseSlotIsTaken = false
    private var queuedParses: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []
    private let beforeRequest: (@Sendable (Int) -> Void)?
    private let beforeSynchronousParse: (@Sendable (Int) -> Void)?

    public init() {
        beforeRequest = nil
        beforeSynchronousParse = nil
    }

    init(beforeRequest: @escaping @Sendable (Int) -> Void,
         beforeSynchronousParse: @escaping @Sendable (Int) -> Void) {
        self.beforeRequest = beforeRequest
        self.beforeSynchronousParse = beforeSynchronousParse
    }

    /// Pure: text in → document out.
    public func parse(
        _ text: String,
        options: MarkdownParseOptions = .default,
        revision: Int
    ) async throws -> MarkdownDocument {
        dispatchPrecondition(condition: .notOnQueue(.main))

        try Task.checkCancellation()
        beforeRequest?(revision)

        let requestID = UUID()
        return try await withTaskCancellationHandler {
            try await acquireParseSlot(requestID)
            defer { releaseParseSlot() }
            try Task.checkCancellation()

            // swift-markdown, the block converter and Yams all recurse once per
            // nesting level. On a cooperative-pool thread (≈512 KB of stack) a few
            // KB of hostile or accidental input — `>` repeated ~700 times, deeply
            // nested emphasis or lists, a YAML flow sequence ~350 deep — overflows
            // it and kills the app, and a crash during open or session restore
            // repeats on every relaunch. The synchronous work therefore runs on a
            // dedicated thread with a large (lazily committed) stack.
            let document = await Self.runOnLargeStack { [self] in
                parseSynchronously(text, options: options, revision: revision)
            }

            try Task.checkCancellation()
            return document
        } onCancel: {
            Task { await self.cancelQueuedParse(requestID) }
        }
    }

    private func acquireParseSlot(_ requestID: UUID) async throws {
        try Task.checkCancellation()
        if !parseSlotIsTaken {
            parseSlotIsTaken = true
            return
        }
        try await withCheckedThrowingContinuation { continuation in
            queuedParses.append((requestID, continuation))
        }
    }

    private func releaseParseSlot() {
        if queuedParses.isEmpty {
            parseSlotIsTaken = false
        } else {
            let next = queuedParses.removeFirst()
            next.continuation.resume()
        }
    }

    private func cancelQueuedParse(_ requestID: UUID) {
        guard let index = queuedParses.firstIndex(where: { $0.id == requestID }) else { return }
        let canceled = queuedParses.remove(at: index)
        canceled.continuation.resume(throwing: CancellationError())
    }

    /// Stack for the parse thread. Only touched pages are committed.
    static let parseThreadStackSize = 1 << 30

    private nonisolated func parseSynchronously(
        _ text: String,
        options: MarkdownParseOptions,
        revision: Int
    ) -> MarkdownDocument {
        beforeSynchronousParse?(revision)
        let sourceMap = SourceMap(text: text)

        let extraction = FrontMatterExtractor.extract(from: text)
        let bodyText = extraction?.body ?? text
        let bodyLineOffset = extraction?.closingLineNumber ?? 0
        let frontMatter = extraction.map { ext in
            FrontMatter(
                raw: ext.raw,
                lineRange: 1 ... ext.closingLineNumber,
                values: parseYAML(ext.raw)
            )
        }

        // swift-markdown 0.8.0 always enables GFM; only directives are optional.
        var parseOptions: ParseOptions = []
        if options.blockDirectives {
            parseOptions.insert(.parseBlockDirectives)
        }
        let document = Document(parsing: bodyText, options: parseOptions)

        let fallbackRange = 1 ... max(1, sourceMap.lineCount)
        let converter = BlockConverter(bodyLineOffset: bodyLineOffset)
        var result = converter.convert(document, parentRange: fallbackRange)
        if options.blockDirectives {
            result = DirectiveSourceCoverage.preservingVisibleContent(
                result,
                body: bodyText,
                offset: bodyLineOffset
            ) {
                converter.convert(Document(parsing: bodyText), parentRange: fallbackRange)
            }
        }

        let fingerprint = MarkdownSourceFingerprint.sha256(text)
        // Native Preview/Export deliberately interpret directives as ordinary Markdown.
        // Their source authority uses whole-body CommonMark scope, not independently parsed directive runs.
        let factualDocument = options.blockDirectives ? Document(parsing: bodyText) : document
        let facts = sourceFacts(
            factualDocument,
            original: text,
            sourceMap: sourceMap,
            bodyLineOffset: bodyLineOffset,
            fingerprint: fingerprint
        )
        return MarkdownDocument(
            body: bodyText,
            bodyLineOffset: bodyLineOffset,
            blocks: result.blocks,
            headings: result.headings,
            frontMatter: frontMatter,
            sourceMap: sourceMap,
            revision: revision,
            options: options,
            sourceSHA256: fingerprint,
            sourceFacts: facts
        )
    }

    private nonisolated func sourceFacts(
        _ document: Document, original: String, sourceMap: SourceMap, bodyLineOffset: Int, fingerprint: String
    ) -> MarkdownSourceFacts? {
        guard !original.utf8.contains(0), let references = document.parserReferenceDefinitions else { return nil }
        let definitions = references.map { reference in
            MarkdownSourceReferenceDefinition(source: reference.source, useRanges: reference.useRanges.map { range in
                MarkdownSourcePoint(line: range.lowerBound.line + bodyLineOffset, column: range.lowerBound.column) ..<
                    MarkdownSourcePoint(line: range.upperBound.line + bodyLineOffset, column: range.upperBound.column)
            })
        }
        return MarkdownSourceFactProjection.project(
            source: .init(text: original, map: sourceMap, sha256: fingerprint), root: document as any Markup,
            referenceDefinitions: definitions,
            reversedChildren: { $0.children.reversed() },
            describe: { sourceNode($0, bodyLineOffset: bodyLineOffset) }
        )
    }

    private nonisolated func sourceNode(_ node: any Markup, bodyLineOffset: Int) -> MarkdownSourceNode {
        func ranged(_ kind: MarkdownSourceNode.Kind) -> MarkdownSourceNode {
            let range = node.range.map {
                MarkdownSourcePoint(line: $0.lowerBound.line + bodyLineOffset, column: $0.lowerBound.column) ..<
                    MarkdownSourcePoint(line: $0.upperBound.line + bodyLineOffset, column: $0.upperBound.column)
            }
            return MarkdownSourceNode(kind: kind, range: range)
        }

        switch node {
        case is Text:
            return ranged(.text)
        case is Paragraph, is Heading, is Table.Cell:
            return MarkdownSourceNode(kind: .container, range: nil)
        case is CodeBlock, is HTMLBlock:
            return MarkdownSourceNode(kind: .opaque, range: nil)
        case is InlineCode, is InlineHTML:
            return ranged(.literal)
        case let image as Image:
            return ranged(.image(source: image.source, title: image.title))
        case let link as Link:
            return ranged(.link(destination: link.destination, title: link.title))
        case is SoftBreak, is LineBreak:
            return MarkdownSourceNode(kind: .lineBreak, range: nil)
        case is InlineMarkup:
            return ranged(.inline)
        default:
            return MarkdownSourceNode(kind: .other, range: nil)
        }
    }

    // MARK: - YAML front matter

    private nonisolated func parseYAML(_ raw: String) -> [String: FrontMatterValue]? {
        guard !Self.exceedsYAMLAliasBudget(raw) else { return nil }
        // Composition can reuse a collection at every alias. Bound that work
        // before the key check walks every occurrence of the collection.
        // Yams force-unwraps a mapping key's scalar construction, so a sequence/mapping/alias key
        // (`[ref]: x`, `? [a, b]`, `{a: b}: c`) traps the process. Only load documents whose keys are all scalars.
        guard let tree = try? Yams.compose(yaml: raw), !Self.exceedsYAMLExpansionBudget(tree),
              Self.hasOnlyScalarKeys(tree),
              let root = try? Yams.load(yaml: raw)
        else {
            return nil
        }
        guard let mapping = root as? [String: Any] else {
            return nil
        }
        return mapping.compactMapValues { convertYAMLValue($0) }
    }
}

// MARK: - Block conversion

private struct BlockConverter {
    /// Nesting deeper than this is never authored by hand. The converted tree is
    /// a nested value type that every consumer walks — and whose release —
    /// recurses once per level, on whatever (small) thread drops the last
    /// reference, so the depth is bounded here rather than trusted.
    static let maxDepth = 128

    let bodyLineOffset: Int

    func convert(_ document: Document, parentRange: ClosedRange<Int>) -> MarkdownConversionResult {
        var blocks: [MarkdownBlock] = []
        var headings: [HeadingItem] = []
        let children = document.children.compactMap { $0 as? BlockMarkup }
        blocks.reserveCapacity(children.count)
        // The document's own first line is the first line of the BODY, which sits
        // after any front matter.
        let bodyRange = min(parentRange.upperBound, bodyLineOffset + 1) ... parentRange.upperBound
        let ranges = resolvedRanges(of: children, within: bodyRange)
        for (block, range) in zip(children, ranges) {
            let result = convert(block, range: range, depth: 0)
            blocks.append(result.block)
            headings.append(contentsOf: result.headings)
        }
        return MarkdownConversionResult(blocks: blocks, headings: headings)
    }

    func convert(
        _ node: BlockMarkup,
        range: ClosedRange<Int>,
        depth: Int
    ) -> (block: MarkdownBlock, headings: [HeadingItem]) {
        var childBlocks: [MarkdownBlock] = []
        var headings: [HeadingItem] = []
        let blockKind = kind(for: node)

        if let heading = node as? Heading {
            headings.append(HeadingItem(
                level: heading.level,
                title: heading.plainText,
                lineRange: range
            ))
        }

        // Paragraphs and headings contain inline elements only.
        if depth < Self.maxDepth, !node.isEmpty, blockKind != .paragraph, !(node is Heading) {
            let children = node.children.compactMap { $0 as? BlockMarkup }
            let ranges = resolvedRanges(of: children, within: range, clampsToParent: true)
            for (child, childRange) in zip(children, ranges) {
                let result = convert(child, range: childRange, depth: depth + 1)
                childBlocks.append(result.block)
                headings.append(contentsOf: result.headings)
            }
        }
        let code = (node as? CodeBlock)?.code
        return (
            block: MarkdownBlock(kind: blockKind, lineRange: range, children: childBlocks, codeContent: code),
            headings: headings
        )
    }

    /// Line ranges for sibling blocks, repaired where swift-markdown 0.8 reports
    /// them wrongly: a paragraph directly followed by a table has NO range (and
    /// the table's range starts on the paragraph's line), and a setext heading
    /// directly followed by another block extends one line into it. Siblings
    /// never overlap, so a missing range is the gap before the next sibling, a
    /// table starts at its header row, and an overlap is clamped to the line
    /// before the next sibling.
    private func resolvedRanges(
        of children: [BlockMarkup],
        within parent: ClosedRange<Int>,
        clampsToParent: Bool = false
    ) -> [ClosedRange<Int>] {
        guard !children.isEmpty else { return [] }
        // Record each sibling's reported bounds and the next known start in
        // one backward pass. The forward pass can then repair missing ranges
        // using the end of the previous sibling.
        var bounds: [(range: ClosedRange<Int>?, nextStart: Int?)] = []
        bounds.reserveCapacity(children.count)
        var following: Int?
        for child in children.reversed() {
            var range = originalLineRange(for: child)
            // A table's reported range starts at the preceding paragraph's first
            // line. Its real first line is its header row: one line per body row,
            // one delimiter line, then the header.
            if let table = child as? Table, let reported = range {
                let start = max(reported.lowerBound, reported.upperBound - (table.body.childCount + 1))
                range = start ... reported.upperBound
            }
            bounds.append((range, following))
            following = range?.lowerBound ?? following
        }

        var resolved: [ClosedRange<Int>] = []
        resolved.reserveCapacity(children.count)
        var previousEnd = parent.lowerBound - 1
        for sibling in bounds.reversed() {
            let start = sibling.range?.lowerBound ?? (previousEnd + 1)
            var end = sibling.range?.upperBound ?? ((sibling.nextStart ?? (parent.upperBound + 1)) - 1)
            if let nextStart = sibling.nextStart, end >= nextStart {
                end = nextStart - 1
            }
            // A child of a container never extends past it. swift-markdown reports an unterminated fence inside a
            // list item or quote as running on through the following item/paragraph.
            if clampsToParent {
                end = min(end, parent.upperBound)
            }
            end = max(start, end)
            resolved.append(start ... end)
            previousEnd = end
        }
        return resolved
    }

    private func kind(for node: BlockMarkup) -> BlockKind {
        if let listKind = listKind(for: node) {
            return listKind
        }

        switch node {
        case let heading as Heading:
            return .heading(level: heading.level)
        case is Paragraph:
            return .paragraph
        case let codeBlock as CodeBlock:
            let language = codeBlock.language.flatMap { languageToken(from: $0) }
            return .codeBlock(language: language)
        case is BlockQuote:
            return .blockQuote
        case let table as Table:
            return .table(columnCount: table.maxColumnCount)
        case is ThematicBreak:
            return .thematicBreak
        case is HTMLBlock:
            return .htmlBlock
        default:
            return .custom(String(describing: type(of: node)))
        }
    }

    private func listKind(for node: BlockMarkup) -> BlockKind? {
        switch node {
        case let orderedList as OrderedList:
            return .orderedList(startIndex: Int(orderedList.startIndex))
        case is UnorderedList:
            return .unorderedList
        case let listItem as ListItem:
            let taskState: BlockKind.TaskState? = listItem.checkbox.map {
                $0 == .checked ? .checked : .unchecked
            }
            return .listItem(taskState: taskState)
        default:
            return nil
        }
    }

    private func languageToken(from infoString: String) -> String? {
        let token = infoString.split(separator: " ", omittingEmptySubsequences: true).first
        return token.map { String($0).lowercased() }
    }

    private func originalLineRange(for node: Markup) -> ClosedRange<Int>? {
        guard let range = node.range else { return nil }
        let startLine = max(1, range.lowerBound.line + bodyLineOffset)
        // swift-markdown SourceRange upperBound is exclusive. When it sits at
        // column 1 it points to the line after the content; otherwise it sits
        // on the content's last line (e.g. a single-line node with no trailing
        // newline reports upperBound.line == lowerBound.line).
        let rawEndLine = range.upperBound.line
        let endLine = max(startLine, (range.upperBound.column == 1 ? rawEndLine - 1 : rawEndLine) + bodyLineOffset)
        return startLine ... endLine
    }
}
