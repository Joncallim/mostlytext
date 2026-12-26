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

    @Test
    func permanentFailuresAndLiteralDiagnosticsDoNotTriggerMoreWork() async throws {
        let errors: [(any Error)?] = [
            MermaidRenderError.invalidSyntax("rendering timed out"),
            MermaidRenderError.sourceTooLarge(byteCount: 9_000_000),
            MermaidRenderError.outputTooLarge(byteCount: 9_000_000),
            NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "renderer unavailable"]),
            nil, // Missing PNG.
        ]
        for error in errors {
            let renderer = TestRenderer()
            renderer.firstFailure = error
            let window = mount(Block(engine: .mermaid, source: "graph LR", renderer: renderer))
            defer { window.close() }
            try await HeadingNativeHarness.requireOwnAccessibilityRole()
            _ = try await waitFor("mermaidDiagramError", in: window)
            #expect(find("mermaidDiagramRetry", in: window) == nil)
            #expect(renderer.inputs.count == 1)
        }
    }

    @Test(arguments: [200, 64, 47])
    func translatedRetryFitsTheAvailableColumn(_ points: Int) async throws {
        let column = CGFloat(points)
        let request = MutableRequest()
        let renderer = TestRenderer()
        let window = mount(MutableBlock(request: request, renderer: renderer).frame(width: column).clipped())
        defer { window.close() }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        let choices = [("en", "Retry"), ("fr", "Réessayer"), ("ja", "再試行"), ("pl", "Spróbuj ponownie")]
        for (language, translation) in choices {
            request.language = language
            try await wait {
                guard let node = find("mermaidDiagramRetry", in: window) else { return false }
                let button: AnyObject = node
                return button.accessibilityTitle?() == translation || button.accessibilityLabel?() == translation
            }
            let node = try #require(find("mermaidDiagramRetry", in: window))
            let button: AnyObject = node
            let bounds = try #require(button.accessibilityFrame?())
            let width = (translation as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width
            #expect(bounds.width >= (points == 200 ? width : 20))
            #expect(bounds.height >= 16)
            #expect(bounds.minX >= window.frame.midX - column / 2)
            #expect(bounds.maxX <= window.frame.midX + column / 2)
            #expect(window.convertToScreen(window.contentLayoutRect).contains(bounds))
            #expect(renderer.inputs.count == 1)
        }
        try press(#require(find("mermaidDiagramRetry", in: window)))
        _ = try await waitFor("mermaidDiagramImage", in: window)
        #expect(renderer.inputs.count == 2)
    }

    @Test
    func equalSourceInAnotherBlockDoesNotRetryWithItsNeighbour() async throws {
        let first = TestRenderer()
        let second = TestRenderer()
        let window = mount(VStack {
            Block(engine: .mermaid, source: "graph LR", renderer: first)
            Block(engine: .mermaid, source: "graph LR", renderer: second)
        })
        defer { window.close() }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        try await wait { first.inputs.count == 1 && second.inputs.count == 1 }
        try await press(waitFor("mermaidDiagramRetry", in: window))
        _ = try await waitFor("mermaidDiagramImage", in: window)
        #expect([first.inputs.count, second.inputs.count].sorted() == [1, 2])
        #expect(find("mermaidDiagramRetry", in: window) != nil)
    }

    enum Replacement: CaseIterable {
        case spelling, context, removal, anotherFailure
    }

    @Test(arguments: Replacement.allCases)
    func changingTheRequestDiscardsHeldResultsAndAnotherFailureAllowsRetry(_ change: Replacement) async throws {
        let request = MutableRequest()
        let renderer = TestRenderer()
        renderer.holdSecond = true
        renderer.lateSuccess = change == .context || change == .removal
        let window = mount(MutableBlock(request: request, renderer: renderer))
        defer {
            renderer.release()
            window.close()
        }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        let oldButton = try await waitFor("mermaidDiagramRetry", in: window)
        try press(oldButton)
        try await wait { renderer.holding }
        #expect(find("mermaidDiagramRetry", in: window) == nil)
        #expect(find("mermaidDiagramImage", in: window) == nil)
        switch change {
        case .spelling:
            request.decomposed = true
        case .context:
            request.screen = true
        case .removal:
            request.visible = false
        case .anotherFailure:
            break
        }
        if change == .removal {
            try await wait { find("mermaidDiagramLoading", in: window) == nil }
        } else if change != .anotherFailure {
            // The new image must arrive while the old task is still suspended.
            try await wait { renderer.inputs.count == 3 }
            _ = try await waitFor("mermaidDiagramImage", in: window)
            try #require(renderer.inputs.count == 3)
            #expect((renderer.inputs[1] != renderer.inputs[2]) == (change == .spelling))
            #expect((renderer.contexts[1] != renderer.contexts[2]) == (change == .context))
        }
        renderer.release()
        try await wait { renderer.cancelledOnReturn != nil }
        #expect(renderer.cancelledOnReturn == (change != .anotherFailure))
        if change == .anotherFailure {
            let next = try await waitFor("mermaidDiagramRetry", in: window)
            #expect(renderer.inputs.count == 2)
            try press(next)
            _ = try await waitFor("mermaidDiagramImage", in: window)
        }
        #expect(renderer.inputs.count == (change == .removal ? 2 : 3))
        #expect(find("mermaidDiagramError", in: window) == nil)
        #expect((find("mermaidDiagramImage", in: window) != nil) == (change != .removal))
    }

    @Observable
    fileprivate final class MutableRequest {
        var decomposed = false
        var screen = false
        var visible = true
        var language = "en"
    }

    private struct MutableBlock: View {
        let request: MutableRequest
        let renderer: TestRenderer

        var body: some View {
            if request.visible {
                MermaidDiagramBlockView(
                    source: request.decomposed ? "Cafe\u{301}" : "Café",
                    context: MermaidRenderContext(destination: request.screen ? .screen : .print),
                    renderer: renderer
                )
                .environment(\.locale, Locale(identifier: request.language))
            }
        }
    }

    private func wait(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while !predicate(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(predicate())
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

    var firstFailure: (any Error)? = MermaidRenderError.timedOut
    var holdSecond = false
    var lateSuccess = false
    var holding: Bool {
        held != nil
    }

    private var held: CheckedContinuation<Void, Never>?
    private(set) var cancelledOnReturn: Bool?

    func release() {
        held?.resume()
        held = nil
    }

    func render(_ fence: MermaidFence, context: MermaidRenderContext) async throws -> RenderedMermaidDiagram {
        if isFirst(fence.source, context.fingerprint) {
            if let firstFailure {
                throw firstFailure
            }
            return .init(svg: svg, pngData: nil, naturalWidth: 48, naturalHeight: 24)
        }
        if holdSecond, inputs.count == 2 {
            await withCheckedContinuation { held = $0 }
            cancelledOnReturn = Task.isCancelled
            if !lateSuccess {
                throw MermaidRenderError.rendererUnavailable
            }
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
