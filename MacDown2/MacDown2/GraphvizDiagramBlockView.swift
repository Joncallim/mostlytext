import AppKit
import DiagramsGraphviz
import SwiftUI

/// Renders one ```dot```/```graphviz``` fence's diagram inline in the
/// native preview (epic-21-implementation.md §3.5, §5 Slice 4). Mirrors
/// `D2DiagramBlockView` exactly: displays `RenderedGraphvizDiagram.svg`
/// directly via `NSImage(data:)`, no raster snapshot needed.
struct GraphvizDiagramBlockView: View {
    private let request: DiagramPreviewBlock.Request
    private let context: GraphvizRenderContext
    private let renderer: any GraphvizDiagramRendering

    init(source: String, context: GraphvizRenderContext, renderer: any GraphvizDiagramRendering) {
        request = DiagramPreviewBlock.Request(source, fingerprint: context.fingerprint)
        self.context = context
        self.renderer = renderer
    }

    var body: some View {
        DiagramPreviewBlock(request: request, identifier: "graphvizDiagram", render: render)
    }

    private func render() async -> DiagramPreviewBlock.Output? {
        let fence = GraphvizFence(source: request.source, sourceRange: 0 ..< 0)
        do {
            let diagram = try await renderer.render(fence, context: context)
            guard !Task.isCancelled else { return nil }
            guard let svgData = diagram.svg.data(using: .utf8), let image = NSImage(data: svgData) else {
                return .failed(.noPreviewImage)
            }
            return .rendered(image, width: diagram.naturalWidth, height: diagram.naturalHeight, svg: diagram.svg)
        } catch {
            guard !Task.isCancelled else { return nil }
            return .failed(Self.describe(error))
        }
    }

    private static func describe(_ error: Error) -> DiagramFailurePresentation {
        guard let renderError = error as? GraphvizRenderError else {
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
