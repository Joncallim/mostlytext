import Foundation

/// Generic only to keep upstream AST types inside ParseEngine.swift. These
/// synchronous closures cannot retain or export a parser node to a consumer.
enum MarkdownSourceFactProjection {
    struct Source {
        let text: String
        let map: SourceMap
        let sha256: String
    }

    private struct Pending<Node> {
        let node: Node
        let container: Int?
        let depth: Int
    }

    private struct RawLink {
        let range: Range<MarkdownSourcePoint>
        let destination: String?
        let title: String?
    }

    private struct RawFacts {
        var containers: [[Range<MarkdownSourcePoint>]] = []
        var literals: [Range<MarkdownSourcePoint>] = []
        var links: [RawLink] = []
        var images: [RawLink] = []

        func requestedPoints(for references: [MarkdownSourceReferenceDefinition]) -> Set<MarkdownSourcePoint> {
            var points: Set<MarkdownSourcePoint> = []
            func include(_ range: Range<MarkdownSourcePoint>) {
                points.insert(range.lowerBound)
                points.insert(range.upperBound)
            }
            for container in containers {
                for range in container {
                    include(range)
                }
            }
            for range in literals {
                include(range)
            }
            for link in links {
                include(link.range)
            }
            for reference in references {
                for range in reference.useRanges {
                    include(range)
                }
            }
            return points
        }
    }

    static func project<Node>(
        source: Source, root: Node,
        referenceDefinitions: [MarkdownSourceReferenceDefinition] = [],
        reversedChildren: (Node) -> some Sequence<Node>, describe: (Node) -> MarkdownSourceNode
    ) -> MarkdownSourceFacts? {
        // In ASCII, the existing line index can resolve each point as it is
        // used. Validate collected ranges as they enter the projection, including interior
        // points that would otherwise be hidden by merging a container's range.
        let asciiOffset: ((MarkdownSourcePoint) -> Int?)? = if source.text.utf8.count == source.map.utf16Length {
            { source.map.utf16Offset(ofLine: $0.line, asciiColumn: $0.column) }
        } else {
            nil
        }
        guard let raw = collect(
            root: root, reversedChildren: reversedChildren, describe: describe, asciiOffset: asciiOffset
        ) else { return nil }
        guard let offset = asciiOffset ?? resolvedOffsets(for: raw, source: source, references: referenceDefinitions)
        else { return nil }
        func convert(_ range: Range<MarkdownSourcePoint>) -> Range<Int>? {
            guard let lower = offset(range.lowerBound), let upper = offset(range.upperBound), lower <= upper
            else { return nil }
            return lower ..< upper
        }
        let units = Array(source.text.utf16)
        guard let containers = resolveContainers(
            raw.containers,
            sourceMap: source.map,
            units: units,
            offset: offset,
            convert: convert
        )
        else { return nil }
        let literals = raw.literals.compactMap(convert).sorted { $0.lowerBound < $1.lowerBound }
        var links: [MarkdownSourceLink] = []
        for link in raw.links {
            guard let range = convert(link.range),
                  let resolved = MarkdownSourceLinkProjection.project(
                      range: range, units: units, literals: literals, destination: link.destination, title: link.title
                  ) else { return nil }
            links.append(resolved)
        }
        var images: [MarkdownSourceImage] = []
        for image in raw.images {
            guard let range = convert(image.range), !range.isEmpty else { return nil }
            images.append(MarkdownSourceImage(fullRange: range, source: image.destination, title: image.title))
        }
        guard let definitions = resolveReferences(referenceDefinitions, convert: convert) else { return nil }
        return MarkdownSourceFacts(
            sourceSHA256: source.sha256, inlineRegions: containers.regions, literalRanges: literals,
            continuationPrefixes: containers.prefixes,
            links: links.sorted { $0.fullRange.lowerBound < $1.fullRange.lowerBound },
            referenceDefinitions: definitions,
            images: images.sorted { $0.fullRange.lowerBound < $1.fullRange.lowerBound }
        )
    }

    private static func resolvedOffsets(
        for raw: RawFacts, source: Source, references: [MarkdownSourceReferenceDefinition]
    ) -> ((MarkdownSourcePoint) -> Int?)? {
        let points = raw.requestedPoints(for: references)
        guard let offsets = MarkdownSourceCoordinates.resolve(points, in: source.text, sourceMap: source.map)
        else { return nil }
        return { offsets[$0] }
    }

    private static func resolveReferences(
        _ references: [MarkdownSourceReferenceDefinition], convert: (Range<MarkdownSourcePoint>) -> Range<Int>?
    ) -> [MarkdownReferenceDefinition]? {
        var result: [MarkdownReferenceDefinition] = []
        for reference in references {
            var uses: [Range<Int>] = []
            for original in reference.useRanges {
                guard let range = convert(original), !range.isEmpty else { return nil }
                uses.append(range)
            }
            result.append(MarkdownReferenceDefinition(source: reference.source, useRanges: uses))
        }
        return result
    }

    private static func collect<Node>(
        root: Node, reversedChildren: (Node) -> some Sequence<Node>, describe: (Node) -> MarkdownSourceNode,
        asciiOffset: ((MarkdownSourcePoint) -> Int?)?
    ) -> RawFacts? {
        var pending = [Pending(node: root, container: nil, depth: 0)]
        var raw = RawFacts()
        while let item = pending.popLast() {
            guard item.depth <= 128 else { return nil }
            let node = describe(item.node)
            var container = item.container
            guard append(node, container: &container, raw: &raw, asciiOffset: asciiOffset) else { return nil }
            switch node.kind {
            case .opaque, .text, .literal, .image: continue
            default: break
            }
            for child in reversedChildren(item.node) {
                pending.append(Pending(node: child, container: container, depth: item.depth + 1))
            }
        }
        return raw
    }

    private static func append(
        _ node: MarkdownSourceNode, container: inout Int?, raw: inout RawFacts,
        asciiOffset: ((MarkdownSourcePoint) -> Int?)?
    ) -> Bool {
        switch node.kind {
        case .container:
            container = raw.containers.count
            raw.containers.append([])
        case .inline where container == nil, .text where container == nil:
            return node.range != nil
        case .inline, .text, .literal, .link, .image:
            return appendRange(node, container: container, raw: &raw, asciiOffset: asciiOffset)
        case .opaque, .lineBreak, .other: break
        }
        return true
    }

    private static func appendRange(
        _ node: MarkdownSourceNode, container: Int?, raw: inout RawFacts,
        asciiOffset: ((MarkdownSourcePoint) -> Int?)?
    ) -> Bool {
        guard let range = node.range else { return false }
        if let asciiOffset, asciiOffset(range.lowerBound) == nil || asciiOffset(range.upperBound) == nil {
            return false
        }
        if let container {
            raw.containers[container].append(range)
        }
        switch node.kind {
        case .literal:
            raw.literals.append(range)
        case let .image(source, title):
            raw.literals.append(range)
            raw.images.append(RawLink(range: range, destination: source, title: title))
        case let .link(destination, title):
            raw.links.append(RawLink(range: range, destination: destination, title: title))
        default:
            break
        }
        return true
    }

    private static func resolveContainers(
        _ containers: [[Range<MarkdownSourcePoint>]], sourceMap: SourceMap, units: [UInt16],
        offset: (MarkdownSourcePoint) -> Int?,
        convert: (Range<MarkdownSourcePoint>) -> Range<Int>?
    ) -> (regions: [Range<Int>], prefixes: [Range<Int>])? {
        var regions: [Range<Int>] = []
        var prefixes: [Range<Int>] = []
        regions.reserveCapacity(containers.count)
        for container in containers {
            guard let first = container.first else { continue }
            var lower = first.lowerBound
            var upper = first.upperBound
            for range in container.dropFirst() {
                lower = min(lower, range.lowerBound)
                upper = max(upper, range.upperBound)
            }
            guard let region = convert(lower ..< upper) else { return nil }
            regions.append(region)
            if lower.line < upper.line {
                guard let continuation = continuationPrefixes(container, firstLine: lower.line,
                                                              sourceMap: sourceMap, units: units, offset: offset)
                else { return nil }
                prefixes.append(contentsOf: continuation)
            }
        }
        regions.sort { $0.lowerBound < $1.lowerBound }
        for index in regions.indices.dropFirst() {
            guard regions[index - 1].upperBound <= regions[index].lowerBound else { return nil }
        }
        return (regions, Array(Set(prefixes)).sorted { $0.lowerBound < $1.lowerBound })
    }

    private static func continuationPrefixes(
        _ container: [Range<MarkdownSourcePoint>], firstLine: Int,
        sourceMap: SourceMap, units: [UInt16], offset: (MarkdownSourcePoint) -> Int?
    ) -> [Range<Int>]? {
        var starts: [Int: MarkdownSourcePoint] = [:]
        for range in container where range.lowerBound.line > firstLine {
            let point = range.lowerBound
            starts[point.line] = min(starts[point.line] ?? point, point)
        }
        var prefixes: [Range<Int>] = []
        for (line, point) in starts {
            guard line > 0, line <= sourceMap.lineCount, let end = offset(point) else { return nil }
            let start = sourceMap.lineStartOffsets[line - 1]
            // A later node can follow a multiline link destination/title. That
            // authored syntax is not a removable container prefix.
            if start < end, units[start ..< end].allSatisfy({ $0 == 32 || $0 == 9 || $0 == 62 }) {
                prefixes.append(start ..< end)
            }
        }
        return prefixes
    }
}
