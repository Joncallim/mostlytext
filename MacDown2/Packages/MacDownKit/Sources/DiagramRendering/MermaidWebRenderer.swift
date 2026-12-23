import Diagrams
import DiagramWebKitPool
import Foundation

/// Renders Mermaid in a bounded, offscreen WebKit pool. The shared pool owns
/// cancellation, construction and once-settled script evaluation. Admission
/// closes during shutdown; a new pool starts only after the old one retires.
public actor MermaidWebRenderer: MermaidDiagramRendering {
    public static let defaultMaxOutputBytes = 2 * 1024 * 1024

    private let maxOutputBytes: Int
    private let includeRaster: Bool
    private let makePool: @Sendable () -> DiagramWebKitPool
    private var pool: DiagramWebKitPool?
    private var retirement: (id: UUID, task: Task<Void, Never>)?

    public init(
        poolSize: Int = 2,
        timeout: Duration = DiagramWebKitPool.defaultScriptTimeout,
        maxOutputBytes: Int = MermaidWebRenderer.defaultMaxOutputBytes,
        includeRaster: Bool = true,
        runsWithoutWindowThrottling: Bool = false
    ) {
        let boundedSize = max(1, poolSize)
        makePool = {
            DiagramWebKitPool(
                harnessResourceName: "harness",
                bundle: Bundle.module,
                poolSize: boundedSize,
                timeout: timeout,
                runsWithoutWindowThrottling: runsWithoutWindowThrottling
            )
        }
        self.maxOutputBytes = maxOutputBytes
        self.includeRaster = includeRaster
        pool = makePool()
    }

    /// Supplies deterministic page factories for lifecycle tests.
    init(
        pool: DiagramWebKitPool,
        makePool: @escaping @Sendable () -> DiagramWebKitPool,
        maxOutputBytes: Int = MermaidWebRenderer.defaultMaxOutputBytes,
        includeRaster: Bool = true
    ) {
        self.pool = pool
        self.makePool = makePool
        self.maxOutputBytes = maxOutputBytes
        self.includeRaster = includeRaster
    }

    /// Prepare the bundled page for the first admissible fence without
    /// evaluating authored content. The caller still renders in order.
    /// A failed load uses that fence’s one attempt, just like a direct render.
    /// A later fence can still acquire a fresh page from the same pool.
    public func prepareBatch(_ fences: [MermaidFence]) async -> ArraySlice<MermaidFence> {
        guard !Task.isCancelled else { return [] }
        let admitted = fences.filter {
            !$0.source.isEmpty && DiagramSourceBudget.byteCountIfOversized($0.source) == nil
        }
        guard !admitted.isEmpty else { return [] }
        do {
            let activePool = try availablePool()
            try await activePool.withPage { _ in }
            return Task.isCancelled ? [] : admitted[...]
        } catch is CancellationError {
            return []
        } catch {
            return Task.isCancelled ? [] : admitted.dropFirst()
        }
    }

    public func render(_ fence: MermaidFence, context: MermaidRenderContext) async throws -> RenderedMermaidDiagram {
        try Task.checkCancellation()
        if let byteCount = DiagramSourceBudget.byteCountIfOversized(fence.source) {
            try Task.checkCancellation()
            throw MermaidRenderError.sourceTooLarge(byteCount: byteCount)
        }
        let activePool = try availablePool()
        let options = (limit: maxOutputBytes, raster: includeRaster)
        do {
            let result = try await activePool.withPage { page in
                try await page.evaluate(
                    "return await window.__macdownRenderMermaid(source, theme, maxOutputBytes, includeRaster);",
                    arguments: [
                        "source": fence.source,
                        "theme": context.palette.rendererArguments,
                        "maxOutputBytes": options.limit,
                        "includeRaster": options.raster,
                    ]
                )
            }
            if let byteCount = result.outputTooLargeByteCount {
                throw MermaidRenderError.outputTooLarge(byteCount: byteCount)
            }
            guard result.succeeded else {
                throw Self.failure(for: result.message)
            }
            guard let svg = result.svg else {
                throw MermaidRenderError.rendererUnavailable
            }
            guard result.width.isFinite, result.height.isFinite, result.width > 0, result.height > 0 else {
                throw MermaidRenderError.rendererUnavailable
            }
            let byteCount = svg.utf8.count
            guard byteCount <= options.limit else {
                throw MermaidRenderError.outputTooLarge(byteCount: byteCount)
            }
            let pngData = result.pngBase64.flatMap { Data(base64Encoded: $0) }
            if let pngData, pngData.count > options.limit {
                throw MermaidRenderError.outputTooLarge(byteCount: pngData.count)
            }
            return RenderedMermaidDiagram(
                svg: svg,
                pngData: pngData,
                naturalWidth: result.width,
                naturalHeight: result.height
            )
        } catch DiagramPoolError.timedOut {
            throw MermaidRenderError.timedOut
        } catch DiagramPoolError.pageUnavailable {
            throw MermaidRenderError.rendererUnavailable
        }
    }

    /// The helper can reject the palette or its own generated image. Match only
    /// whole helper messages so a parser diagnostic can quote the same text.
    static func failure(for message: String?) -> MermaidRenderError {
        guard let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .rendererUnavailable
        }
        switch message {
        case "diagram exceeds raster pixel limit", "diagram exceeds vector viewport limit",
             "invalid SVG dimensions", "invalid SVG root", "invalid raster output",
             "rasterization failed", "unsupported diagram palette":
            return .rendererUnavailable
        default:
            return .invalidSyntax(message)
        }
    }

    /// Closes admission to the current generation and waits for its pages
    /// and constructions to retire. A later render may create a fresh pool.
    public func shutdown() async {
        if retirement != nil {
            await finishRetirement()
            return
        }
        guard let oldPool = pool else { return }
        pool = nil
        retirement = (UUID(), Task { await oldPool.shutdown() })
        await finishRetirement()
    }

    private func availablePool() throws -> DiagramWebKitPool {
        try Task.checkCancellation()
        guard retirement == nil else {
            throw MermaidRenderError.rendererUnavailable
        }
        if let pool {
            return pool
        }
        let fresh = makePool()
        pool = fresh
        return fresh
    }

    private func finishRetirement() async {
        guard let current = retirement else { return }
        await current.task.value
        if retirement?.id == current.id {
            retirement = nil
        }
    }
}
