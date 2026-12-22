import D2Rendering
import DiagramRendering
import Diagrams
import DiagramsD2
import DiagramsGraphviz
import DiagramWebKitPool
import GraphvizRendering
import Testing

@Suite("Diagram source admission")
struct DiagramSourceAdmissionTests {
    @Test func defaultRendererBudgetsMatchMeasuredPolicy() {
        #expect(DiagramWebKitPool.defaultAdmissionTimeout == .seconds(15))
        #expect(DiagramWebKitPool.defaultScriptTimeout == .seconds(5))
        #expect(DiagramSourceBudget.maximumUTF8Bytes == 64 * 1024)
        #expect(MermaidWebRenderer.defaultMaxOutputBytes == 2 * 1024 * 1024)
        #expect(D2WebRenderer.defaultMaxOutputBytes == 2 * 1024 * 1024)
        #expect(GraphvizWebRenderer.defaultMaxOutputBytes == 2 * 1024 * 1024)
        let mermaid = MermaidDiagramCache.Budget.standard
        let d2Cache = D2DiagramCache.Budget.standard
        let graphviz = GraphvizDiagramCache.Budget.standard
        for entries in [mermaid.maxEntries, d2Cache.maxEntries, graphviz.maxEntries] {
            #expect(entries == 128)
        }
        for bytes in [mermaid.maxAggregateSVGBytes, d2Cache.maxAggregateSVGBytes, graphviz.maxAggregateSVGBytes] {
            #expect(bytes == 8 * 1024 * 1024)
        }
    }

    @Test func byteBoundaryUsesUTF8WithoutCopyingSource() {
        let limit = DiagramSourceBudget.maximumUTF8Bytes
        #expect(DiagramSourceBudget.byteCountIfOversized(String(repeating: "a", count: limit)) == nil)
        #expect(DiagramSourceBudget.byteCountIfOversized(String(repeating: "a", count: limit + 1)) == limit + 1)
        #expect(DiagramSourceBudget.byteCountIfOversized(String(repeating: "é", count: limit / 2)) == nil)
        #expect(DiagramSourceBudget.byteCountIfOversized(String(repeating: "é", count: limit / 2 + 1)) == limit + 2)
    }

    @Test func allEnginesRefuseOversizedSourceBeforeCreatingAPage() async {
        let source = String(repeating: "x", count: DiagramSourceBudget.maximumUTF8Bytes + 1)
        let range = 0 ..< source.utf16.count
        let mermaid = MermaidWebRenderer()
        do {
            _ = try await mermaid.render(MermaidFence(source: source, sourceRange: range), context: .neutralLight)
            Issue.record("Mermaid accepted an oversized authored source")
        } catch let error as MermaidRenderError {
            #expect(error == .sourceTooLarge(byteCount: source.utf8.count))
        } catch {
            Issue.record("Mermaid returned \(error)")
        }
        await mermaid.shutdown()

        let d2Renderer = D2WebRenderer()
        do {
            _ = try await d2Renderer.render(D2Fence(source: source, sourceRange: range), context: .neutralLight)
            Issue.record("D2 accepted an oversized authored source")
        } catch let error as D2RenderError {
            #expect(error == .sourceTooLarge(byteCount: source.utf8.count))
        } catch {
            Issue.record("D2 returned \(error)")
        }
        await d2Renderer.shutdown()

        let graphviz = GraphvizWebRenderer()
        do {
            _ = try await graphviz.render(GraphvizFence(source: source, sourceRange: range), context: .neutralLight)
            Issue.record("Graphviz accepted an oversized authored source")
        } catch let error as GraphvizRenderError {
            #expect(error == .sourceTooLarge(byteCount: source.utf8.count))
        } catch {
            Issue.record("Graphviz returned \(error)")
        }
        await graphviz.shutdown()
    }

    @Test func cancelledWorkKeepsCancellationPrecedenceOverSourceRefusal() async {
        let source = String(repeating: "x", count: DiagramSourceBudget.maximumUTF8Bytes + 1)
        let range = 0 ..< source.utf16.count
        let mermaid = MermaidWebRenderer()
        let d2Renderer = D2WebRenderer()
        let graphviz = GraphvizWebRenderer()
        let cancelled = await Task { () -> [Bool] in
            withUnsafeCurrentTask { $0?.cancel() }
            var results: [Bool] = []
            do {
                _ = try await mermaid.render(MermaidFence(source: source, sourceRange: range), context: .neutralLight)
                results.append(false)
            } catch is CancellationError {
                results.append(true)
            } catch {
                results.append(false)
            }
            do {
                _ = try await d2Renderer.render(D2Fence(source: source, sourceRange: range), context: .neutralLight)
                results.append(false)
            } catch is CancellationError {
                results.append(true)
            } catch {
                results.append(false)
            }
            do {
                _ = try await graphviz.render(GraphvizFence(source: source, sourceRange: range), context: .neutralLight)
                results.append(false)
            } catch is CancellationError {
                results.append(true)
            } catch {
                results.append(false)
            }
            return results
        }.value
        #expect(cancelled == [true, true, true])
        await mermaid.shutdown()
        await d2Renderer.shutdown()
        await graphviz.shutdown()
    }
}
