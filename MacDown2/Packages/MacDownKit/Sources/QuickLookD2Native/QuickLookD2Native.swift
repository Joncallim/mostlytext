import Contributions
import DiagramsD2
import Foundation
import MarkdownEngine
import OSLog

/// D2 runs inside the disposable, deadline-bound source worker. The C bridge
/// receives only decoded fence bytes and an in-memory file; it cannot open the
/// selected document or publish HTML itself.
@MainActor
public enum QuickLookD2Native {
    private static let logger = Logger(subsystem: "app.mostlytext.quicklook.worker", category: "d2-native")
    private static let maximumSourceBytes = 65536
    private static let maximumSVGBytes = 2 * 1024 * 1024

    public static func render(
        document: MarkdownDocument, sourceText: String, generation: UInt, publishDeadline: Double,
        onAccepted: @MainActor ([ContributionResult]) -> Void
    ) -> [ContributionResult] {
        resolve(
            document: document, sourceText: sourceText, generation: generation,
            publishDeadline: publishDeadline, onAccepted: onAccepted
        )
    }

    static func resolve(
        document: MarkdownDocument, sourceText: String, generation: UInt, publishDeadline: Double,
        load: () -> EmbeddedD2.Render? = { EmbeddedD2.render },
        now: () -> Double = { ProcessInfo.processInfo.systemUptime },
        onAccepted: @MainActor ([ContributionResult]) -> Void
    ) -> [ContributionResult] {
        let fences = D2FenceScanner.scan(document, sourceText: sourceText)
        let cutoff = publishDeadline - 0.25
        var results: [ContributionResult] = []
        for fence in fences {
            guard now() < cutoff else { break }
            guard !fence.source.isEmpty, fence.source.utf8.count <= maximumSourceBytes else { continue }
            guard let render = load() else {
                logger.error("Native D2 image unavailable; preserving authored source")
                break
            }
            guard now() < cutoff else { break }
            guard let svg = renderSVG(fence.source, using: render) else {
                logger.error("Static D2 unavailable; preserving authored fence")
                continue
            }
            guard now() < cutoff else { break }
            results.append(ContributionResult(
                contributionID: "d2",
                content: ContributionContent(
                    sourceRange: fence.sourceRange, placement: .block, representation: .html(svg)
                ),
                sourceGeneration: generation
            ))
            onAccepted(results)
        }
        return results
    }

    private static func renderSVG(_ source: String, using render: EmbeddedD2.Render) -> String? {
        var bytes = source.utf8.map { CChar(bitPattern: $0) }
        var output: UnsafeMutablePointer<CChar>?
        var outputLength: CInt = 0
        let started = ProcessInfo.processInfo.systemUptime
        let status = bytes.withUnsafeMutableBufferPointer { buffer in
            render(buffer.baseAddress, CInt(buffer.count), &output, &outputLength)
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        logger.info("Native D2 call: \(elapsed, privacy: .public) seconds; status: \(status, privacy: .public)")
        defer {
            if let output {
                free(output)
            }
        }
        guard status == 0, let output, outputLength > 0, outputLength <= maximumSVGBytes,
              let raw = String(data: Data(bytes: output, count: Int(outputLength)), encoding: .utf8)
        else { return nil }
        return admittedSVG(raw)
    }

    static func admittedSVG(_ raw: String) -> String? {
        let prolog = #"<?xml version="1.0" encoding="utf-8"?>"#
        let body: String = if raw.hasPrefix(prolog) {
            String(raw.dropFirst(prolog.count))
        } else {
            raw
        }
        guard body.hasPrefix("<svg "), body.hasSuffix("</svg>"),
              let openingEnd = body.firstIndex(of: ">") else { return nil }
        let opening = String(body[...openingEnd])
        guard let range = opening.range(of: #"viewBox="[^"]+""#, options: .regularExpression) else {
            return nil
        }
        let value = opening[range].dropFirst(#"viewBox=""#.count).dropLast()
        let dimensions = value.split(whereSeparator: { $0.isWhitespace || $0 == "," }).compactMap { Double($0) }
        guard dimensions.count == 4, dimensions.allSatisfy(\.isFinite),
              dimensions[2] > 0, dimensions[3] > 0,
              dimensions[2] <= 65536, dimensions[3] <= 65536,
              dimensions[2] <= (64 * 1024 * 1024) / dimensions[3]
        else { return nil }

        // D2 emits unused sketch CSS with unresolved paint URLs even for a
        // plain diagram. Remove only that known dormant rule form. Active or
        // unfamiliar references remain for the passive composer's validator
        // to refuse.
        guard body.range(
            of: #"class\s*=\s*["'][^"']*sketch-overlay-"#, options: .regularExpression
        ) == nil else { return body }
        let dormantRule = #"\.sketch-overlay-(?:N[1-7]|B[1-6]|AA[245]|AB[45])\{fill:url\(#streaks-"#
            + #"(?:darker|bright|dark|normal)-d2-[0-9]+\);mix-blend-mode:"#
            + #"(?:lighten|darken|overlay|color-burn)\}"#
        return removingDormantRules(in: body, matching: dormantRule)
    }

    private static func removingDormantRules(in body: String, matching pattern: String) -> String? {
        var cursor = body.startIndex
        var output = ""
        while let opening = body.range(of: "<style ", range: cursor ..< body.endIndex) {
            guard let content = body.range(of: ">", range: opening.upperBound ..< body.endIndex),
                  let closing = body.range(of: "</style>", range: content.upperBound ..< body.endIndex)
            else { return nil }
            output += body[cursor ..< content.upperBound]
            output += String(body[content.upperBound ..< closing.lowerBound])
                .replacingOccurrences(of: pattern, with: "", options: .regularExpression)
            output += body[closing.lowerBound ..< closing.upperBound]
            cursor = closing.upperBound
        }
        output += body[cursor...]
        return output
    }
}
