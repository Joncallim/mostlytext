import AppKit
import Contributions
import CryptoKit
import ExportService
import Foundation
@testable import MacDown2
import MarkdownEngine
import PDFKit
import Testing
import Themes

/// Replays the UID-502 private temporary-folder sequence from issue #11.
@Suite("PDF export after HTML in a private temporary folder", .serialized)
@MainActor
struct PDFExportTemporaryDestinationTests {
    private nonisolated static var enabled: Bool {
        #if PDF_PAGINATION_PROBE
            true
        #else
            false
        #endif
    }

    @Test(.enabled(if: enabled, "requires the bounded hosted PDF pagination qualification"))
    func exportingHTMLThenPDFPreservesSourceAndPublishesPDF() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MostlyTextAcceptancePDF-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("export-canary.md")
        let htmlURL = directory.appendingPathComponent("export-canary.html")
        let pdfURL = directory.appendingPathComponent("export-canary.pdf")
        let source = "# Export canary\n\nPDFCANARY47 **bold** paragraph\n\n- first\n- second\n"
        try Data(source.utf8).write(to: sourceURL)
        let request = ExportRequest(text: source, sourceGeneration: 1, theme: BundledThemes.light)
        let htmlAdmission = try ExportDestinationAdmission(capturing: htmlURL, protecting: [sourceURL])
        _ = try await ExportService.exportHTML(
            request, to: .html(url: htmlURL, mode: .standalone(style: .embedded)),
            admission: htmlAdmission
        )
        #expect(try String(contentsOf: htmlURL, encoding: .utf8).contains("PDFCANARY47"))

        let pdfAdmission = try ExportDestinationAdmission(capturing: pdfURL, protecting: [sourceURL])
        let prepared = try await ExportService.prepare(request, target: .pdf(url: pdfURL))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 800),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.close() }
        try await PDFExportAdapter.export(prepared, to: pdfURL, admission: pdfAdmission, modalWindow: window)
        let pdfBytes = try Data(contentsOf: pdfURL)
        let pdf = try #require(PDFDocument(data: pdfBytes))
        #expect(pdf.pageCount == 1)
        #expect(pdf.string?.contains("PDFCANARY47") == true)
        #expect(try Data(contentsOf: sourceURL) == Data(source.utf8))
        try await verifyDiagramPagination(in: directory, window: window)
    }

    private static let signedAlphaSmoke = #"""
    # MostlyText signed-alpha smoke

    This is disposable test text. **Bold**, `inline code`, café, 日本語, and 🙂.

    ## Preview and export

    Inline math $x^2+\frac{1}{2}$ and a block:

    $$
    \sum_{n=1}^{3} n = 6
    $$

    ```mermaid
    graph LR
      A[Start] --> B[Finish]
    ```

    ```d2
    start -> finish
    ```

    ```dot
    digraph smoke { start -> finish }
    ```
    """# + "\n"

    private func verifyDiagramPagination(in directory: URL, window: NSWindow) async throws {
        let source = Self.signedAlphaSmoke
        let digest = SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
        try #require(digest == "90c4377998319528e43ba902411fe32bad91891c0cfcddf7261a609976e86f7f")
        let document = try await ParseEngine().parse(source, revision: 1)
        let registry = ContributionRegistry.standardForExport(theme: BundledThemes.light, isPrintTarget: true)
        let results = try await registry.run(document: document, sourceText: source, sourceGeneration: 1)
        for renderer in ["d2", "mermaid", "graphviz"] {
            let result = try #require(results.first { $0.contributionID == renderer })
            let content = try #require(result.content)
            let fragment = try #require(Self.svgFragment(from: content.representation))
            try #require(fragment.contains("<svg"))
            try #require(!result.diagnostics.contains { $0.severity == .error })
        }
        let adaptation = ExportContributionAdapter.adapt(results, destination: .pdfExport)
        try adaptation.requirePublication()
        let destination = directory.appendingPathComponent("native-smoke.pdf")
        let prepared = try await ExportService.prepare(
            ExportRequest(text: source, sourceGeneration: 1, theme: BundledThemes.light,
                          contributions: adaptation.contributions),
            target: .pdf(url: destination)
        )
        try #require(prepared.bodyHTML.components(separatedBy: "class=\"md-derived-block\"").count == 4)
        try #require(prepared.bodyHTML.contains(#"class="md-d2-print-viewport" style="width: 287.0px""#))
        try await PDFExportAdapter.export(prepared, to: destination, modalWindow: window)
        let pdf = try #require(PDFDocument(url: destination))
        #expect((1 ... 2).contains(pdf.pageCount))
        let pageText = (0 ..< pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }
        // D2 and Graphviz use the same lowercase labels. Requiring equal
        // counts on each page detects splitting either diagram, even when
        // the other one is printed on the same page.
        let starts = pageText.map { $0.components(separatedBy: "start").count - 1 }
        let finishes = pageText.map { $0.components(separatedBy: "finish").count - 1 }
        #expect(starts.reduce(0, +) == 2)
        #expect(starts == finishes)
        #expect(pdf.string?.contains("café") == true)
        #expect(pdf.string?.contains("Preview and export") == true)
    }

    private static func svgFragment(from representation: ContributionRepresentation) -> String? {
        guard case let .html(fragment) = representation else { return nil }
        return fragment
    }
}
