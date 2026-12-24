import AppKit
import Diagrams
import DiagramsD2
import DiagramsGraphviz
@testable import MacDown2
import SwiftUI
import Testing

/// Exercise SwiftUI's actual action in a mounted production block. No polling
/// for side effects in a different window and no synthetic call to a retry API.
@Suite(.serialized)
@MainActor
struct DiagramPreviewRecoveryTests {
    enum Engine: String, CaseIterable {
        case mermaid, graphviz
        case diagramD2 = "d2"

        fileprivate var prefix: String {
            rawValue + "Diagram"
        }
    }

    @Test(arguments: Engine.allCases)
    func retriesOneFailedBlockWithoutChangingSource(_ engine: Engine) async throws {
        let renderer = TestRenderer()
        let source = "A -> Café\r\n"
        let block = Block(engine: engine, source: source, renderer: renderer)
        let window = mount(block)
        defer { window.close() }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        _ = try await waitFor(engine.prefix + "Error", in: window)
        #expect(renderer.inputs == [Data(source.utf8)])
        let button = try #require(find(engine.prefix + "Retry", in: window))
        try press(button)
        _ = try await waitFor(engine.prefix + "Image", in: window)
        #expect(find(engine.prefix + "Error", in: window) == nil)
        #expect(find(engine.prefix + "Retry", in: window) == nil)
        #expect(renderer.inputs == [Data(source.utf8), Data(source.utf8)])
        #expect(renderer.contexts.first == renderer.contexts.last)
    }

    private struct Block: View {
        let engine: Engine
        let source: String
        let renderer: TestRenderer

        var body: some View {
            switch engine {
            case .mermaid:
                MermaidDiagramBlockView(source: source, context: .neutralLight, renderer: renderer)
            case .diagramD2:
                D2DiagramBlockView(source: source, context: .neutralLight, renderer: renderer)
            case .graphviz:
                GraphvizDiagramBlockView(source: source, context: .neutralLight, renderer: renderer)
            }
        }
    }

    private func mount(_ block: some View) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 420, height: 200),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = NSHostingView(rootView: block.frame(width: 420, height: 200))
        window.orderFront(nil)
        return window
    }

    private func press(_ node: NSObject) throws {
        let control: AnyObject = node
        let pressed = control.accessibilityPerformPress?()
        try #require(pressed == true)
    }

    private func find(_ id: String, in window: NSWindow) -> NSObject? {
        guard let content = window.contentView else { return nil }
        let selector = NSSelectorFromString("accessibilityIdentifier")
        return HeadingNativeHarness.nodes(in: content).first {
            $0.responds(to: selector) && $0.perform(selector)?.takeUnretainedValue() as? String == id
        }
    }

    private func waitFor(_ id: String, in window: NSWindow) async throws -> NSObject {
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while ContinuousClock.now < deadline {
            window.contentView?.layoutSubtreeIfNeeded()
            if let node = find(id, in: window) {
                return node
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(find(id, in: window), "Expected visible \(id)")
    }
}

@MainActor
private final class TestRenderer: MermaidDiagramRendering, D2DiagramRendering, GraphvizDiagramRendering {
    private(set) var inputs: [Data] = []
    private(set) var contexts: [String] = []
    private let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="48" height="24"><rect width="48" height="24"/></svg>
    """

    private func isFirst(_ source: String, _ context: String) -> Bool {
        inputs.append(Data(source.utf8))
        contexts.append(context)
        return inputs.count == 1
    }

    func render(_ fence: MermaidFence, context: MermaidRenderContext) async throws -> RenderedMermaidDiagram {
        if isFirst(fence.source, context.fingerprint) {
            throw MermaidRenderError.timedOut
        }
        let png = Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
        return .init(svg: svg, pngData: png, naturalWidth: 48, naturalHeight: 24)
    }

    func render(_ fence: D2Fence, context: D2RenderContext) async throws -> RenderedD2Diagram {
        if isFirst(fence.source, context.fingerprint) {
            throw D2RenderError.rendererUnavailable
        }
        return .init(svg: svg, naturalWidth: 48, naturalHeight: 24)
    }

    func render(_ fence: GraphvizFence, context: GraphvizRenderContext) async throws -> RenderedGraphvizDiagram {
        if isFirst(fence.source, context.fingerprint) {
            throw GraphvizRenderError.timedOut
        }
        return .init(svg: svg, naturalWidth: 48, naturalHeight: 24)
    }
}
