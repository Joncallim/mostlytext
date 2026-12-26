import AppKit
import Diagrams
import SwiftUI

/// Renders one ```mermaid``` fence's diagram inline in the native preview
/// (epic-20-implementation.md §7.2). Displays `RenderedMermaidDiagram.pngData`
/// — a real WebKit-rendered raster snapshot, not `svg` — because AppKit's
/// own SVG decoder cannot reliably display real Mermaid output (see the
/// Slice 4 as-built note at the top of the architecture document, and
/// `RenderedMermaidDiagram`'s own doc comment for the full finding).
/// `svg` remains genuinely vector and is what Export uses; this view's own
/// on-screen `Image` never touches it, but it is kept alongside the raster
/// image so the "Copy as SVG" context menu (issue #86) can copy the real
/// vector markup rather than the raster snapshot the user sees on screen.
struct MermaidDiagramBlockView: View {
    private let request: DiagramPreviewBlock.Request
    private let context: MermaidRenderContext
    private let renderer: any MermaidDiagramRendering

    init(source: String, context: MermaidRenderContext, renderer: any MermaidDiagramRendering) {
        request = DiagramPreviewBlock.Request(source, fingerprint: context.fingerprint)
        self.context = context
        self.renderer = renderer
    }

    var body: some View {
        DiagramPreviewBlock(request: request, identifier: "mermaidDiagram", render: render)
    }

    private func render() async -> DiagramPreviewBlock.Output? {
        let fence = MermaidFence(source: request.source, sourceRange: 0 ..< 0)
        do {
            let diagram = try await renderer.render(fence, context: context)
            guard !Task.isCancelled else { return nil }
            guard let pngData = diagram.pngData, let image = NSImage(data: pngData) else {
                return .failed(.noPreviewImage)
            }
            return .rendered(image, width: diagram.naturalWidth, height: diagram.naturalHeight, svg: diagram.svg)
        } catch {
            guard !Task.isCancelled else { return nil }
            return .failed(Self.describe(error))
        }
    }

    private static func describe(_ error: Error) -> DiagramFailurePresentation {
        guard let renderError = error as? MermaidRenderError else {
            return .literal(error.localizedDescription)
        }
        switch renderError {
        case let .invalidSyntax(message): return .literal(message)
        case .timedOut: return .timedOut
        case .sourceTooLarge: return .sourceTooLarge
        case let .outputTooLarge(byteCount):
            return .outputTooLarge(byteCount: byteCount)
        case .rendererUnavailable: return .rendererUnavailable
        }
    }
}
