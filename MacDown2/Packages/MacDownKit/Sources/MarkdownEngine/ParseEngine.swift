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

        // Read the default whole-body structure once. Preview and Export
        // deliberately interpret directives as ordinary Markdown. Only the
        // optional block view uses the editable directive tree.
        let factualDocument = ParsedStructure(parsing: bodyText)
        let fallbackRange = 1 ... max(1, sourceMap.lineCount)
        let converter = BlockConverter(bodyLineOffset: bodyLineOffset)
        let result: MarkdownConversionResult
        if options.blockDirectives {
            let directives = Document(parsing: bodyText, options: [.parseBlockDirectives])
            result = DirectiveSourceCoverage.preservingVisibleContent(
                converter.convert(ParsedStructure(directives), parentRange: fallbackRange),
                body: bodyText,
                offset: bodyLineOffset
            ) {
                converter.convert(factualDocument, parentRange: fallbackRange)
            }
        } else {
            result = converter.convert(factualDocument, parentRange: fallbackRange)
        }

        let fingerprint = MarkdownSourceFingerprint.sha256(text)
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
        _ document: ParsedStructure, original: String, sourceMap: SourceMap, bodyLineOffset: Int, fingerprint: String
    ) -> MarkdownSourceFacts? {
        guard !containsNUL(original), let references = document.references else { return nil }
        let definitions = references.map { reference in
            MarkdownSourceReferenceDefinition(source: reference.source, useRanges: reference.useRanges.map { range in
                MarkdownSourcePoint(line: range.lowerBound.line + bodyLineOffset, column: range.lowerBound.column) ..<
                    MarkdownSourcePoint(line: range.upperBound.line + bodyLineOffset, column: range.upperBound.column)
            })
        }
        return MarkdownSourceFactProjection.project(
            source: .init(text: original, map: sourceMap, sha256: fingerprint), root: document.root,
            referenceDefinitions: definitions,
            reversedChildren: { $0.children.reversed() },
            describe: { sourceNode($0, bodyLineOffset: bodyLineOffset) }
        )
    }

    /// cmark replaces NUL. Scan the original UTF-8 bytes before trusting any source positions.
    private nonisolated func containsNUL(_ text: String) -> Bool {
        text.utf8.withContiguousStorageIfAvailable { bytes in
            guard let start = bytes.baseAddress else { return false }
            return memchr(start, 0, bytes.count) != nil
        } ?? text.utf8.contains(0)
    }

    private nonisolated func sourceNode(
        _ node: ParsedStructure.Node, bodyLineOffset: Int
    ) -> MarkdownSourceNode {
        func ranged(_ kind: MarkdownSourceNode.Kind) -> MarkdownSourceNode {
            let range = node.range.map {
                MarkdownSourcePoint(line: $0.lowerBound.line + bodyLineOffset, column: $0.lowerBound.column) ..<
                    MarkdownSourcePoint(line: $0.upperBound.line + bodyLineOffset, column: $0.upperBound.column)
            }
            return MarkdownSourceNode(kind: kind, range: range)
        }

        switch node.kind {
        case .text:
            return ranged(.text)
        case .paragraph, .heading, .cell:
            return MarkdownSourceNode(kind: .container, range: nil)
        case .code, .htmlBlock:
            return MarkdownSourceNode(kind: .opaque, range: nil)
        case .literal:
            return ranged(.literal)
        case let .image(source, title):
            return ranged(.image(source: source, title: title))
        case let .link(destination, title):
            return ranged(.link(destination: destination, title: title))
        case .lineBreak:
            return MarkdownSourceNode(kind: .lineBreak, range: nil)
        case .inline:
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

    func convert(_ document: ParsedStructure, parentRange: ClosedRange<Int>) -> MarkdownConversionResult {
        // Append in document order without allocating a heading list per child.
        var headings: [HeadingItem] = []
        let bodyRange = min(parentRange.upperBound, bodyLineOffset + 1) ... parentRange.upperBound
        let blocks = convertChildren(of: document.root, within: bodyRange, depth: 0, headings: &headings)
        return MarkdownConversionResult(blocks: blocks, headings: headings)
    }

    private func convertChildren(
        of parent: ParsedStructure.Node, within range: ClosedRange<Int>,
        depth: Int, headings: inout [HeadingItem]
    ) -> [MarkdownBlock] {
        // A single, ranged block has no sibling overlap to repair. A nested
        // fence can still extend past its parent. Tables need header repair.
        if parent.children.count == 1, let block = parent.children.first,
           block.isBlock, let reported = originalLineRange(for: block) {
            let end = depth > 0 ? min(range.upperBound, reported.upperBound) : reported.upperBound
            let bounds = reported.lowerBound ... max(reported.lowerBound, end)
            return [convert(block, range: bounds, depth: depth, headings: &headings)]
        }
        let children = parent.children.filter(\.isBlock)
        let ranges = resolvedRanges(of: children, within: range, clampsToParent: depth > 0)
        var blocks: [MarkdownBlock] = []
        blocks.reserveCapacity(children.count)
        for index in children.indices {
            blocks.append(convert(children[index], range: ranges[index], depth: depth, headings: &headings))
        }
        return blocks
    }

    private func convert(
        _ node: ParsedStructure.Node,
        range: ClosedRange<Int>,
        depth: Int,
        headings: inout [HeadingItem]
    ) -> MarkdownBlock {
        let kind: BlockKind
        switch node.kind {
        case .paragraph:
            return MarkdownBlock(kind: .paragraph, lineRange: range)
        case let .heading(level, title):
            headings.append(HeadingItem(level: level, title: title, lineRange: range))
            return MarkdownBlock(kind: .heading(level: level), lineRange: range)
        case let .code(info, code):
            let language = info.flatMap { languageToken(from: $0) }
            return MarkdownBlock(kind: .codeBlock(language: language), lineRange: range, codeContent: code)
        case let .table(columns, _):
            return MarkdownBlock(kind: .table(columnCount: columns), lineRange: range)
        default:
            kind = structuralKind(for: node.kind)
        }
        let children = depth < Self.maxDepth && !node.children.isEmpty
            ? convertChildren(of: node, within: range, depth: depth + 1, headings: &headings)
            : []
        return MarkdownBlock(kind: kind, lineRange: range, children: children)
    }

    private func structuralKind(for kind: ParsedStructure.Kind) -> BlockKind {
        switch kind {
        case let .orderedList(start):
            .orderedList(startIndex: start)
        case .unorderedList:
            .unorderedList
        case let .listItem(checkbox):
            .listItem(taskState: checkbox.map { $0 == .checked ? .checked : .unchecked })
        case .blockQuote:
            .blockQuote
        case .thematicBreak:
            .thematicBreak
        case .htmlBlock:
            .htmlBlock
        case let .otherBlock(name):
            .custom(name)
        case .document:
            .custom("Document")
        default:
            // Inline nodes and table internals are excluded by convertChildren.
            .custom(String(describing: kind))
        }
    }

    /// Line ranges for sibling blocks, repaired where swift-markdown 0.8 reports
    /// them wrongly: a paragraph directly followed by a table has NO range (and
    /// the table's range starts on the paragraph's line), and a setext heading
    /// directly followed by another block extends one line into it. Siblings
    /// never overlap, so a missing range is the gap before the next sibling, a
    /// table starts at its header row, and an overlap is clamped to the line
    /// before the next sibling.
    private func resolvedRanges(
        of children: [ParsedStructure.Node],
        within parent: ClosedRange<Int>,
        clampsToParent: Bool
    ) -> [ClosedRange<Int>] {
        guard !children.isEmpty else { return [] }
        // Record each sibling's reported bounds and the next known start in
        // one backward pass. The forward pass can then repair missing ranges
        // using the end of the previous sibling.
        var bounds: [(range: ClosedRange<Int>?, nextStart: Int?)] = []
        bounds.reserveCapacity(children.count)
        var following: Int?
        for child in children.reversed() {
            let range = originalLineRange(for: child)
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

    private func languageToken(from infoString: String) -> String? {
        let token = infoString.split(separator: " ", omittingEmptySubsequences: true).first
        return token.map { String($0).lowercased() }
    }

    private func originalLineRange(for node: ParsedStructure.Node) -> ClosedRange<Int>? {
        guard let range = node.range else { return nil }
        let startLine = max(1, range.lowerBound.line + bodyLineOffset)
        // swift-markdown SourceRange upperBound is exclusive. When it sits at
        // column 1 it points to the line after the content; otherwise it sits
        // on the content's last line (e.g. a single-line node with no trailing
        // newline reports upperBound.line == lowerBound.line).
        let rawEndLine = range.upperBound.line
        let endLine = max(startLine, (range.upperBound.column == 1 ? rawEndLine - 1 : rawEndLine) + bodyLineOffset)
        // The parser may include a preceding paragraph in a table's range.
        // Start at the header, one delimiter and the body rows before the end.
        if case let .table(_, rows) = node.kind {
            return max(startLine, endLine - (rows + 1)) ... endLine
        }
        return startLine ... endLine
    }
}
