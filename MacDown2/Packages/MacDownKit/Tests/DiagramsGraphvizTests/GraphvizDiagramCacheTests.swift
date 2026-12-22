@testable import DiagramsGraphviz
import Foundation
import Testing

private actor CountingRenderer: GraphvizDiagramRendering {
    private(set) var callCount = 0
    var failNextCall = false

    func render(_ fence: GraphvizFence, context _: GraphvizRenderContext) async throws -> RenderedGraphvizDiagram {
        callCount += 1
        if failNextCall {
            failNextCall = false
            throw GraphvizRenderError.timedOut
        }
        return RenderedGraphvizDiagram(
            svg: "<svg><!-- \(fence.source) --></svg>",
            naturalWidth: 100,
            naturalHeight: 100
        )
    }

    func setFailNextCall(_ value: Bool) {
        failNextCall = value
    }
}

@Suite("GraphvizDiagramCache")
struct GraphvizDiagramCacheTests {
    private static let context = GraphvizRenderContext(
        foregroundRed: 0, foregroundGreen: 0, foregroundBlue: 0,
        backgroundRed: 1, backgroundGreen: 1, backgroundBlue: 1
    )

    private static func fence(_ source: String) -> GraphvizFence {
        GraphvizFence(source: source, sourceRange: 0 ..< source.count)
    }

    @Test func renderIsCachedOnIdenticalSourceAndContext() async throws {
        let counting = CountingRenderer()
        let cache = GraphvizDiagramCache(renderer: counting)

        _ = try await cache.render(Self.fence("digraph { a -> b; }"), context: Self.context)
        _ = try await cache.render(Self.fence("digraph { a -> b; }"), context: Self.context)

        #expect(await counting.callCount == 1)
    }

    @Test func screenThemeChangesInvalidateCachedArtwork() async throws {
        let counting = CountingRenderer()
        let cache = GraphvizDiagramCache(renderer: counting)
        let dark = GraphvizRenderContext(
            foregroundRed: 1, foregroundGreen: 1, foregroundBlue: 1,
            backgroundRed: 0, backgroundGreen: 0, backgroundBlue: 0
        )

        _ = try await cache.render(Self.fence("digraph { a -> b; }"), context: Self.context)
        _ = try await cache.render(Self.fence("digraph { a -> b; }"), context: dark)

        #expect(await counting.callCount == 2)
    }

    @Test func destinationIsPartOfCacheIdentityEvenWithTheSamePalette() async throws {
        let counting = CountingRenderer()
        let cache = GraphvizDiagramCache(renderer: counting)
        let screen = GraphvizRenderContext(palette: .neutralLight, destination: .screen)
        _ = try await cache.render(Self.fence("digraph { a -> b; }"), context: .neutralLight)
        _ = try await cache.render(Self.fence("digraph { a -> b; }"), context: screen)
        _ = try await cache.render(Self.fence("digraph { a -> b; }"), context: .neutralLight)
        #expect(await counting.callCount == 2)
    }

    @Test func aFailedRenderIsNotCached() async throws {
        let counting = CountingRenderer()
        await counting.setFailNextCall(true)
        let cache = GraphvizDiagramCache(renderer: counting)

        await #expect(throws: GraphvizRenderError.self) {
            _ = try await cache.render(Self.fence("bad"), context: Self.context)
        }
        _ = try await cache.render(Self.fence("bad"), context: Self.context)

        #expect(await counting.callCount == 2)
    }

    @Test func evictsLeastRecentlyUsedWhenEntryCountExceedsBudget() async throws {
        let counting = CountingRenderer()
        let cache = GraphvizDiagramCache(
            budget: .init(maxEntries: 2, maxAggregateSVGBytes: 1024 * 1024),
            renderer: counting
        )

        _ = try await cache.render(Self.fence("one"), context: Self.context)
        _ = try await cache.render(Self.fence("two"), context: Self.context)
        _ = try await cache.render(Self.fence("three"), context: Self.context)

        #expect(await cache.count == 2)

        _ = try await cache.render(Self.fence("one"), context: Self.context)
        #expect(await counting.callCount == 4)
    }

    @Test func countsExactUTF8BytesAndRejectsOversizeWithoutEvictingWarmEntries() async throws {
        let counting = CountingRenderer()
        let bytes = "<svg><!-- é --></svg>".utf8.count
        let cache = GraphvizDiagramCache(
            budget: .init(maxEntries: 8, maxAggregateSVGBytes: 2 * bytes), renderer: counting
        )
        for source in ["é", "β", "é"] {
            _ = try await cache.render(Self.fence(source), context: Self.context)
        }
        #expect(await cache.count == 2)
        #expect(await counting.callCount == 2)

        // A result one byte larger than either prior entry only fits
        // by itself. Both older entries must be evicted.
        _ = try await cache.render(Self.fence("水"), context: Self.context)
        #expect(await cache.count == 1)
        let oversize = Self.fence(String(repeating: "x", count: 2 * bytes))
        for _ in 0 ..< 2 {
            let rendered = try await cache.render(oversize, context: Self.context)
            #expect(rendered.svg.utf8.count > 2 * bytes)
        }
        #expect(await cache.count == 1)
        _ = try await cache.render(Self.fence("水"), context: Self.context)
        #expect(await counting.callCount == 5)
    }
}
