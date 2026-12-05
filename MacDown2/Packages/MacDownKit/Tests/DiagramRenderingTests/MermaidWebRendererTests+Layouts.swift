@testable import DiagramRendering
import Testing

extension MermaidWebRendererTests {
    @Test(arguments: [
        """
        mindmap
          root((Planets))
            Inner
              Mercury
            Outer
              Jupiter
        """,
        """
        architecture-beta
          service mercury(server)[Mercury]
          service jupiter(database)[Jupiter]
          mercury:R -- L:jupiter
        """,
    ])
    func retainedCytoscapeLayoutsRenderWithTheBundledEngine(_ source: String) async throws {
        let renderer = MermaidWebRenderer(poolSize: 1)
        let diagram = try await renderer.render(Self.fence(source), context: Self.context)
        #expect(diagram.svg.contains("Mercury"))
        #expect(diagram.svg.contains("Jupiter"))
        #expect(diagram.naturalWidth > 0)
        #expect(diagram.naturalHeight > 0)
        #expect(diagram.pngData?.isEmpty == false)
        await renderer.shutdown()
    }
}
