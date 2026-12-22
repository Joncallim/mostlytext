import CryptoKit
import Darwin
import ExportService
import FileCore
import Foundation
@testable import QuickLookSource
import Testing

struct QuickLookSourceFallbackTests {
    @Test func sourceOnlyFallbackIsEscapedAndBoundedBeforeMarkdownRendering() async throws {
        let source = "# Heading & <script>bad()</script>\n[link](https://example.invalid/go)\n"
        let fallback = try #require(String(
            bytes: QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: source), encoding: .utf8
        ))
        #expect(fallback.contains("# Heading &amp; &lt;script&gt;bad()&lt;/script&gt;"))
        #expect(fallback.contains("[link](https://example.invalid/go)"))
        #expect(!fallback.contains("<h1>"))
        #expect(!fallback.contains("<script>"))
        #expect(!fallback.contains("href="))
        #expect(fallback.contains("default-src 'none'; img-src data:"))

        let worst = String(repeating: "\"", count: QuickLookSourceFallback.maximumSourceBytes)
        let maximumFallback = QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: worst)
        #expect(maximumFallback.count <= QuickLookSourceFallback.maximumHTMLBytes)
        #expect(maximumFallback.count > QuickLookSourceFallback.maximumSourceBytes)
        let prepared = try await PassiveMarkdownDocument(source: source)
        let gfm = try #require(QuickLookSourceFallback.renderedReplyHTML(
            for: prepared, contributions: [], sourceGeneration: 1
        ))
        #expect(String(data: gfm, encoding: .utf8)?.contains("<h1>Heading &amp;") == true)
    }

    @Test func rendererRefusalAndOversizeExpansionPreserveEscapedSource() throws {
        let source = "<script>authored</script> &"
        let refused = try #require(String(bytes: QuickLookSourceFallback.html(for: source, render: { _ in "" }),
                                          encoding: .utf8))
        let expanded = String(repeating: "x", count: QuickLookSourceFallback.maximumHTMLBytes + 1)
        let oversized = try #require(String(bytes: QuickLookSourceFallback.html(for: source, render: { _ in expanded }),
                                            encoding: .utf8))
        #expect(QuickLookSourceFallback.htmlIfRendered(for: source, render: { _ in "" }) == nil)
        #expect(QuickLookSourceFallback.htmlIfRendered(for: source, render: { _ in expanded }) == nil)
        for html in [refused, oversized] {
            #expect(html.contains("&lt;script&gt;authored&lt;/script&gt; &amp;"))
            #expect(!html.contains("<script>"))
            #expect(html.utf8.count <= QuickLookSourceFallback.maximumHTMLBytes)
        }
    }

    @Test func authoredActiveMarkupIsNotExecutedOrFetched() async throws {
        let source = "# Head & 😀\r\n<script>alert('x')</script>\n<img src=\"https://example.com/a\">"
        let html = try await withFile(Data(source.utf8)) { file in
            try #require(await String(bytes: QuickLookSourceFallback.replyHTML(for: file), encoding: .utf8))
        }
        #expect(html.contains("<h1>Head &amp; 😀</h1>"))
        #expect(html.contains("<header>MostlyText</header>"))
        #expect(!html.contains("<script"))
        #expect(!html.contains("<img"))
        #expect(!html.contains("example.com"))
        #expect(html.contains("default-src 'none'; img-src data:; base-uri 'none'; form-action 'none'"))
    }

    @Test func sharedGFMStructureHasNoAuthoredURLs() async throws {
        let source = "| Name | Value |\n| --- | --- |\n| one | ~~two~~ |\n\n"
            + "[link](https://example.invalid/page) ![image](https://example.invalid/pixel.png)"
        let html = try await withFile(Data(source.utf8)) { file in
            try #require(await String(bytes: QuickLookSourceFallback.replyHTML(for: file), encoding: .utf8))
        }
        #expect(html.contains("<table>"))
        #expect(html.contains("<del>two</del>"))
        #expect(html.contains("link"))
        #expect(html.contains("image"))
        #expect(!html.contains("example.invalid"))
    }

    @Test func headingDependentContributionCannotReplaceSourceInTheReply() async throws {
        let source = "# Heading\n\n[TOC]\n\n$x^2$\n"
        let toc = (source as NSString).range(of: "[TOC]")
        let math = (source as NSString).range(of: "$x^2$")
        let html = try #require(await String(bytes: QuickLookSourceFallback.replyHTML(
            forSource: source,
            contributions: [
                .init(sourceRange: toc.location ..< NSMaxRange(toc), placement: .block,
                      html: "<nav>NONFUNCTIONAL_TOC</nav>", sourceGeneration: 7,
                      requiresHeadingNavigation: true),
                .init(sourceRange: math.location ..< NSMaxRange(math), placement: .inline,
                      html: "<strong>STATIC_MATH</strong>", sourceGeneration: 7),
            ],
            sourceGeneration: 7
        ), encoding: .utf8))
        #expect(html.contains("[TOC]"))
        #expect(html.contains("STATIC_MATH"))
        #expect(!html.contains("NONFUNCTIONAL_TOC"))
    }

    @Test func generatedRasterURLIsAdmittedWhileAuthoredURLsRemainInert() async throws {
        let source = "# Technical\n\n$x$ and ![remote](https://example.invalid/pixel.png)"
        let math = (source as NSString).range(of: "$x$")
        let item = ExportDerivedContribution(
            sourceRange: math.location ..< (math.location + math.length),
            placement: .inline,
            html: "<img src=\"data:image/png;base64,iVBORw0KGgo=\" alt=\"x\">",
            sourceGeneration: 7
        )
        let prepared = try await PassiveMarkdownDocument(source: source, forContributions: true)
        let acceptedData = try #require(QuickLookSourceFallback.renderedReplyHTML(
            for: prepared, contributions: [item], sourceGeneration: 7
        ))
        let accepted = try #require(String(bytes: acceptedData, encoding: .utf8))
        #expect(accepted.contains("data:image/png;base64,iVBORw0KGgo="))
        #expect(accepted.contains("img-src data:"))
        #expect(!accepted.contains("example.invalid"))
        #expect(!accepted.contains("$x$"))

        let stale = try #require(await String(bytes: QuickLookSourceFallback.replyHTML(
            forSource: source, contributions: [item], sourceGeneration: 8
        ), encoding: .utf8))
        #expect(stale.contains("$x$"))
        #expect(!stale.contains("data:image/png;base64,"))
    }

    @Test func exactSourceCapIsCompleteAndTheNextByteIsRefused() async throws {
        let cap = QuickLookSourceFallback.maximumSourceBytes
        try await withFile(Data(repeating: UInt8(ascii: "x"), count: cap)) { file in
            let html = try #require(await String(bytes: QuickLookSourceFallback.replyHTML(for: file), encoding: .utf8))
            #expect(html.contains(String(repeating: "x", count: cap)))
        }
        _ = try await withFile(Data(repeating: UInt8(ascii: "x"), count: cap + 1)) { file in
            await #expect(throws: QuickLookSourceError.sourceTooLarge) {
                try await QuickLookSourceFallback.replyHTML(for: file)
            }
        }
    }

    @Test func strictDecodingAcceptsBOMButRejectsMalformedBytes() async throws {
        let source = "# 日本語 😀\n"
        let utf16 = try #require(source.data(using: .utf16LittleEndian))
        try await withFile(Data([0xFF, 0xFE]) + utf16) { file in
            let html = try #require(await String(bytes: QuickLookSourceFallback.replyHTML(for: file), encoding: .utf8))
            #expect(html.contains("<h1>日本語 😀</h1>"))
        }
        _ = try await withFile(Data([0xC0, 0xAF])) { file in
            await #expect(throws: FileStoreError.self) {
                try await QuickLookSourceFallback.replyHTML(for: file)
            }
        }
    }

    @Test func automaticallyDetectableEncodingsAndLineEndingsRenderTheSameUnicodeStructure() async throws {
        let source = "# 日本語 😀\n\n| Name | Value |\n| --- | --- |\n| café | مرحبا |\n"
        let reference = try await withFile(Data(source.utf8)) { file in
            try await QuickLookSourceFallback.replyHTML(for: file)
        }
        let utf16LE = try #require(source.data(using: .utf16LittleEndian))
        let utf16BE = try #require(source.data(using: .utf16BigEndian))
        let variants: [Data] = [
            Data([0xEF, 0xBB, 0xBF]) + Data(source.utf8),
            Data([0xFF, 0xFE]) + utf16LE,
            Data([0xFE, 0xFF]) + utf16BE,
            Data(source.replacingOccurrences(of: "\n", with: "\r\n").utf8),
            Data(source.replacingOccurrences(of: "\n", with: "\r").utf8),
        ]
        for bytes in variants {
            let html = try await withFile(bytes) { file in
                try await QuickLookSourceFallback.replyHTML(for: file)
            }
            #expect(html == reference)
        }
        let rendered = try #require(String(data: reference, encoding: .utf8))
        #expect(rendered.contains("<h1>日本語 😀</h1>"))
        #expect(rendered.contains("<table>"))
        #expect(rendered.contains("café"))
        #expect(rendered.contains("مرحبا"))
        #expect(!rendered.contains("�"))
    }

    @Test func malformedOrUndeclaredEncodingIsRefusedRatherThanMisrendered() async throws {
        let invalidUTF16 = Data([0xFF, 0xFE, 0x00, 0xD8]) // Unpaired high surrogate.
        let legacySingleByte = Data([0x63, 0x61, 0x66, 0xE9]) // No explicit encoding metadata.
        for bytes in [invalidUTF16, legacySingleByte] {
            _ = try await withFile(bytes) { file in
                await #expect(throws: FileStoreError.self) {
                    try await QuickLookSourceFallback.replyHTML(for: file)
                }
            }
        }
    }

    @Test func onlyOneRegularSelectedFileIsAdmitted() async throws {
        let remote = try #require(URL(string: "https://example.com/source.md"))
        await #expect(throws: QuickLookSourceError.invalidURL) {
            try await QuickLookSourceFallback.replyHTML(for: remote)
        }
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        await #expect(throws: QuickLookSourceError.notRegularFile) {
            try await QuickLookSourceFallback.replyHTML(for: directory)
        }
        let target = directory.appendingPathComponent("target.md")
        let link = directory.appendingPathComponent("link.md")
        try Data("# Original\n".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        await #expect(throws: QuickLookSourceError.openFailed) {
            try await QuickLookSourceFallback.replyHTML(for: link)
        }
    }

    @Test func transferredDescriptorCannotFollowAReplacedPath() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let selectedURL = directory.appendingPathComponent("selected.md")
        let movedURL = directory.appendingPathComponent("moved.md")
        try Data("# Selected\n".utf8).write(to: selectedURL)
        let selected = try QuickLookSourceFallback.openSelectedFile(selectedURL)
        try FileManager.default.moveItem(at: selectedURL, to: movedURL)
        try Data("# Different\n".utf8).write(to: selectedURL)

        let html = try #require(await String(bytes: QuickLookSourceFallback.replyHTML(
            forOpenDescriptor: selected.fileDescriptor
        ), encoding: .utf8))
        #expect(html.contains("<h1>Selected</h1>"))
        #expect(!html.contains("Different"))
    }

    @Test func aNamedPipeWithoutAWriterCannotBlockTheProvider() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pipe = directory.appendingPathComponent("unwritable.md")
        try #require(mkfifo(pipe.path, S_IRUSR | S_IWUSR) == 0)

        // A separate process owns the potentially blocking call. A regression
        // is killed within the deadline, leaving the test runner responsive.
        let probe = Process()
        probe.executableURL = Bundle(for: TestBundleMarker.self).bundleURL
            .deletingLastPathComponent().appendingPathComponent("QuickLookSourceProbe")
        probe.arguments = [pipe.path]
        let readiness = Pipe()
        probe.standardOutput = readiness
        try probe.run()
        defer { stopIfRunning(probe) }

        // The first launch may still be undergoing macOS policy checks.
        // Require the child to reach main before starting the separate
        // two-second FIFO limit. The probe checks elapsed time as well.
        let descriptor = readiness.fileHandleForReading.fileDescriptor
        var pending = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        var marker: UInt8 = 0
        let ready = poll(&pending, 1, 10000)
        try #require(ready == 1 && pending.revents & Int16(POLLIN) != 0,
                     "Quick Look source probe did not start")
        let count = Darwin.read(descriptor, &marker, 1)
        try #require(count == 1 && marker == 0x52, "Quick Look source probe did not start")
        let deadline = ContinuousClock.now + .seconds(2)
        while probe.isRunning, ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        try #require(!probe.isRunning, "Quick Look source read blocked on a named pipe without a writer")
        #expect(probe.terminationReason == .exit && probe.terminationStatus == 0)
    }

    private func withFile<T>(_ bytes: Data, perform: (URL) async throws -> T) async throws -> T {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("source.md")
        try bytes.write(to: file)
        return try await perform(file)
    }

    private func temporaryDirectory() throws -> URL {
        // /var is a symlink on macOS and the production reader refuses every
        // symlink component, so use the physical temporary directory.
        let directory = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent("mostlytext-ql-source-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private final class TestBundleMarker: NSObject {}
}

struct QuickLookReaderStyleTests {
    @Test func readerStyleIsHashPinnedInBothReplyPaths() async throws {
        let source = "# Portable heading"
        let prepared = try await PassiveMarkdownDocument(source: source)
        let rendered = try #require(QuickLookSourceFallback.renderedReplyHTML(
            for: prepared, contributions: [], sourceGeneration: 1
        ))
        let fallback = QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: source)
        for bytes in [rendered, fallback] {
            let html = try #require(String(data: bytes, encoding: .utf8))
            let pieces = html.components(separatedBy: "<style>")
            try #require(pieces.count == 2)
            let stylesheet = try #require(pieces[1].range(of: "</style>")).lowerBound
            let css = String(pieces[1][..<stylesheet])
            let digest = Data(SHA256.hash(data: Data(css.utf8))).base64EncodedString()
            #expect(html.contains("style-src 'sha256-\(digest)'; style-src-attr 'none'"))
            #expect(!html.contains("'unsafe-inline'"))
            #expect(css.contains("@media (prefers-color-scheme: dark)"))
            #expect(css.contains("overflow-wrap: anywhere"))
        }
    }
}

extension QuickLookSourceFallbackTests {
    @Test func sourceFallbackEscapesEveryDelimiterInsideCombiningSequences() {
        let source = "\r\n&\u{301}<\u{301}>\u{301}\"\u{301}'\u{301}e\u{301} 日本語 🏳️‍🌈\r\n"
        let escaped = "\r\n&amp;\u{301}&lt;\u{301}&gt;\u{301}&quot;\u{301}&#39;\u{301}e\u{301} 日本語 🏳️‍🌈\r\n"
        let reply = QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: source)
        #expect(reply.range(of: Data(escaped.utf8)) != nil)
        #expect(QuickLookSourceFallback.html(for: source, render: { _ in "" }) == reply)
    }

    @Test(arguments: ["\n", "\r", "\r\n"])
    func sourceFallbackPreservesTheFirstBlankLine(lineBreak: String) {
        let source = lineBreak + "First heading"
        let reply = QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: source)
        // The HTML parser consumes one line feed immediately after a pre start tag.
        #expect(reply.range(of: Data("<pre>\n\(source)</pre>".utf8)) != nil)
    }

    private func stopIfRunning(_ probe: Process) {
        if probe.isRunning {
            // A successful exit can race this check; SIGTERM tolerates ESRCH.
            _ = kill(probe.processIdentifier, SIGTERM)
            let graceDeadline = ContinuousClock.now + .milliseconds(200)
            while probe.isRunning, ContinuousClock.now < graceDeadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            if probe.isRunning {
                _ = kill(probe.processIdentifier, SIGKILL)
            }
            let reapDeadline = ContinuousClock.now + .milliseconds(500)
            while probe.isRunning, ContinuousClock.now < reapDeadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            #expect(!probe.isRunning)
        }
    }
}
