import AppKit
import DiagramsD2
import SwiftUI

/// Renders one ```d2``` fence's diagram inline in the native preview
/// (epic-21-implementation.md §3.5, §5 Slice 4). Displays
/// `RenderedD2Diagram.svg` directly via `NSImage(data:)` — unlike
/// Mermaid, no raster snapshot is needed: a real Slice 0 spike confirmed
/// D2's native SVG output (no `<foreignObject>`) displays correctly and
/// crisply via AppKit's own SVG decoder, so this is genuine,
/// resolution-independent vector display on screen, not merely a fixed
/// raster image.
struct D2DiagramBlockView: View {
    private let request: DiagramPreviewBlock.Request
    private let context: D2RenderContext
    private let renderer: any D2DiagramRendering

    init(source: String, context: D2RenderContext, renderer: any D2DiagramRendering) {
        request = DiagramPreviewBlock.Request(source, fingerprint: context.fingerprint)
        self.context = context
        self.renderer = renderer
    }

    var body: some View {
        DiagramPreviewBlock(request: request, identifier: "d2Diagram", render: render)
    }

    private func render() async -> DiagramPreviewBlock.Output? {
        let fence = D2Fence(source: request.source, sourceRange: 0 ..< 0)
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
        guard let renderError = error as? D2RenderError else {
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
