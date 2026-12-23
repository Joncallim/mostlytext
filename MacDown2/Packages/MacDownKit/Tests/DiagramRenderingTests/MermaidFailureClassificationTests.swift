@testable import DiagramRendering
import Diagrams
import Testing

@Suite("Mermaid failure classification")
struct MermaidFailureClassificationTests {
    @Test func observedRasterLimitDoesNotBlameAuthoredSyntax() {
        #expect(MermaidWebRenderer.failure(for: "diagram exceeds raster pixel limit") == .rendererUnavailable)
        #expect(MermaidWebRenderer.failure(for: "diagram exceeds vector viewport limit") == .rendererUnavailable)
        #expect(MermaidWebRenderer.failure(for: "Parse error on line 1") ==
            .invalidSyntax("Parse error on line 1"))
        #expect(MermaidWebRenderer.failure(for: "") == .rendererUnavailable)
        #expect(MermaidWebRenderer.failure(for: nil) == .rendererUnavailable)
        #expect(MermaidWebRenderer.failure(for: " \n") == .rendererUnavailable)
    }

    @Test(arguments: [
        "invalid SVG dimensions",
        "invalid SVG root",
        "invalid raster output",
        "rasterization failed",
        "unsupported diagram palette",
    ])
    func renderingChecksKeepTheirOwnErrorsOutOfTheSyntaxMessage(_ message: String) {
        #expect(MermaidWebRenderer.failure(for: message) == .rendererUnavailable)
        let diagnostic = "Syntax error near '\(message)'"
        #expect(MermaidWebRenderer.failure(for: diagnostic) == .invalidSyntax(diagnostic))
    }
}
