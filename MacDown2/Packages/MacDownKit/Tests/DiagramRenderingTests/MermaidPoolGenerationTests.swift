@testable import DiagramRendering
import Diagrams
@testable import DiagramWebKitPool
import Foundation
import Synchronization
import Testing

@MainActor
struct MermaidPoolGenerationTests {
    @Test func preparationDoesNotLoseLaterFencesAfterOneLoadFailure() async {
        let attempts = Mutex(0)
        let pool = DiagramWebKitPool(poolSize: 1, timeout: .seconds(1)) {
            attempts.withLock { $0 += 1 }
            throw DiagramPoolError.pageUnavailable
        }
        let renderer = MermaidWebRenderer(pool: pool, makePool: { pool })
        let empty = MermaidFence(source: "", sourceRange: 0 ..< 8)
        let oversized = MermaidFence(
            source: String(repeating: "a", count: DiagramSourceBudget.maximumUTF8Bytes + 1),
            sourceRange: 8 ..< 65573
        )
        let first = MermaidFence(source: "graph TD;A-->B", sourceRange: 65573 ..< 65608)
        let next = MermaidFence(source: "graph LR;C-->D", sourceRange: 65608 ..< 65643)
        let skipped = await renderer.prepareBatch([oversized, empty])
        #expect(skipped.isEmpty)
        #expect(attempts.withLock { $0 } == 0)

        let remaining = await renderer.prepareBatch([oversized, empty, first, next])
        #expect(attempts.withLock { $0 } == 1)
        #expect(remaining.map(\.sourceRange) == [next.sourceRange])
        for fence in remaining {
            _ = try? await renderer.render(fence, context: .neutralLight)
        }
        #expect(attempts.withLock { $0 } == 2)
        await renderer.shutdown()
    }

    @Test func cancelledPreparationDoesNotStartAReplacement() async {
        let attempts = Mutex(0)
        let pool = DiagramWebKitPool(poolSize: 1, timeout: .seconds(1)) {
            attempts.withLock { $0 += 1 }
            throw CancellationError()
        }
        let renderer = MermaidWebRenderer(pool: pool, makePool: { pool })
        let fences = [
            MermaidFence(source: "graph TD; A-->B", sourceRange: 0 ..< 17),
            MermaidFence(source: "graph TD; C-->D", sourceRange: 18 ..< 35),
        ]
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await renderer.prepareBatch(fences)
        }
        #expect(await cancelled.value.isEmpty)
        #expect(attempts.withLock { $0 } == 0)
        #expect(await renderer.prepareBatch(fences).isEmpty)
        #expect(attempts.withLock { $0 } == 1)
        await renderer.shutdown()
    }

    @Test func preparationLoadsOnceAndLeavesEvaluationToOrderedRendering() async throws {
        let (bundle, directory) = try makeHarnessBundle()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pages = MermaidPageRegistry()
        let pool = DiagramWebKitPool(poolSize: 1, timeout: .seconds(2)) {
            let page = try await DiagramHarnessPage.make(harnessResourceName: "harness", bundle: bundle)
            await pages.add(page)
            return page
        }
        let renderer = MermaidWebRenderer(pool: pool, makePool: { pool })
        let hold = MermaidFence(source: "hold", sourceRange: 0 ..< 4)
        let next = MermaidFence(source: "graph LR; C-->D", sourceRange: 5 ..< 29)
        let ready = await renderer.prepareBatch([hold, next])
        #expect(ready.map(\.sourceRange) == [hold.sourceRange, next.sourceRange])
        #expect(pages.count == 1)
        #expect(pages.activeCount == 1)
        let result = try await renderer.render(next, context: .neutralLight)
        #expect(result.pngData == Data([1, 2, 3]))
        #expect(pages.count == 1)
        await renderer.shutdown()
        #expect(pages.activeCount == 0)
    }

    @Test func aLaterFenceRendersAfterPageCreationFailedOnce() async throws {
        let (bundle, directory) = try makeHarnessBundle()
        defer { try? FileManager.default.removeItem(at: directory) }
        let attempts = Mutex(0)
        let pool = DiagramWebKitPool(poolSize: 1, timeout: .seconds(2)) {
            let first = attempts.withLock { count in
                count += 1
                return count == 1
            }
            if first {
                throw DiagramPoolError.pageUnavailable
            }
            return try await DiagramHarnessPage.make(harnessResourceName: "harness", bundle: bundle)
        }
        let renderer = MermaidWebRenderer(pool: pool, makePool: { pool })
        let first = MermaidFence(source: "hold", sourceRange: 0 ..< 4)
        let next = MermaidFence(source: "graph LR; C-->D", sourceRange: 5 ..< 29)
        let ready = await renderer.prepareBatch([first, next])
        #expect(ready.map(\.sourceRange) == [next.sourceRange])
        let remaining = try #require(ready.first)
        let result = try await renderer.render(remaining, context: .neutralLight)
        #expect(result.pngData == Data([1, 2, 3]))
        #expect(attempts.withLock { $0 } == 2)
        await renderer.shutdown()
    }

    @Test func repeatedTimeoutAndShutdownRetireEveryPage() async throws {
        let (bundle, directory) = try makeHarnessBundle()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pages = MermaidPageRegistry()
        let readyPages = Mutex<[DiagramHarnessPage]>([])
        defer { readyPages.withLock { $0 }.forEach { $0.teardown() } }
        let makePool: @Sendable () -> DiagramWebKitPool = {
            DiagramWebKitPool(poolSize: 1, timeout: .seconds(5)) {
                let page = readyPages.withLock { queue -> DiagramHarnessPage? in
                    guard !queue.isEmpty else { return nil }
                    return queue.removeFirst()
                }
                guard let page else { throw DiagramPoolError.pageUnavailable }
                await pages.add(page)
                return page
            }
        }
        let renderer = MermaidWebRenderer(pool: makePool(), makePool: makePool)
        let context = MermaidRenderContext(
            foregroundRed: 0, foregroundGreen: 0, foregroundBlue: 0,
            backgroundRed: 1, backgroundGreen: 1, backgroundBlue: 1
        )
        for _ in 0 ..< 3 {
            let page = try await DiagramHarnessPage.make(harnessResourceName: "harness", bundle: bundle)
            readyPages.withLock { $0.append(page) }
            do {
                _ = try await renderer.render(MermaidFence(source: "hold", sourceRange: 0 ..< 4), context: context)
                Issue.record("a never-settling Mermaid evaluation completed")
            } catch {
                #expect(error as? MermaidRenderError == .timedOut)
            }
            await renderer.shutdown()
            #expect(pages.activeCount == 0)
        }
        #expect(pages.count == 3)
    }

    @Test func aNewGenerationWaitsForHeldConstructionToRetire() async throws {
        let (bundle, directory) = try makeHarnessBundle()
        defer { try? FileManager.default.removeItem(at: directory) }
        let heldPage = try await DiagramHarnessPage.make(harnessResourceName: "harness", bundle: bundle)
        defer { heldPage.teardown() }

        let entered = MermaidPoolSignal()
        let release = MermaidPoolSignal()
        let oldPool = DiagramWebKitPool(poolSize: 1, timeout: .seconds(30)) {
            await entered.fire()
            await release.wait()
            return heldPage
        }
        let constructed = Mutex(0)
        let renderer = MermaidWebRenderer(pool: oldPool, makePool: {
            constructed.withLock { $0 += 1 }
            return DiagramWebKitPool(harnessResourceName: "harness", bundle: bundle, poolSize: 1)
        })
        let fence = MermaidFence(source: "graph TD; A-->B;", sourceRange: 0 ..< 17)
        let context = MermaidRenderContext(
            foregroundRed: 0, foregroundGreen: 0, foregroundBlue: 0,
            backgroundRed: 1, backgroundGreen: 1, backgroundBlue: 1
        )
        let first = Task { try await renderer.render(fence, context: context) }
        await entered.wait()
        let shutdown = Task { await renderer.shutdown() }
        for _ in 0 ..< 1000 where await !oldPool.isShuttingDown {
            await Task.yield()
        }
        #expect(await oldPool.isShuttingDown)

        let next = Task { try await renderer.render(fence, context: context) }
        do {
            _ = try await DiagramTimeoutRace.run(timeout: .seconds(2), timeoutError: DiagramPoolError.timedOut) {
                try await next.value
            }
            Issue.record("a render entered a replacement generation before old construction retired")
        } catch {
            #expect(error as? MermaidRenderError == .rendererUnavailable)
        }
        next.cancel()
        #expect(constructed.withLock { $0 } == 0)

        await release.fire()
        await shutdown.value
        #expect(heldPage.isTerminated)
        _ = try? await first.value
        let diagram = try await renderer.render(fence, context: context)
        #expect(diagram.pngData == Data([1, 2, 3]))
        #expect(constructed.withLock { $0 } == 1)
        await renderer.shutdown()
    }

    private func makeHarnessBundle() throws -> (Bundle, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let html = """
        <!doctype html><html><body><script>
        window.__heldMermaidResult = new Promise(function () {});
        window.__macdownRenderMermaid = async function () {
          if (arguments[0] === 'hold') return window.__heldMermaidResult;
          return {ok:true, svg:'<svg xmlns="http://www.w3.org/2000/svg"/>', png:'AQID', width:2, height:3};
        };
        </script></body></html>
        """
        try html.write(to: directory.appendingPathComponent("harness.html"), atomically: true, encoding: .utf8)
        return try (#require(Bundle(url: directory)), directory)
    }
}

@MainActor
private final class MermaidPageRegistry {
    private var pages: [DiagramHarnessPage] = []

    var count: Int {
        pages.count
    }

    var activeCount: Int {
        pages.filter { !$0.isTerminated }.count
    }

    func add(_ page: DiagramHarnessPage) {
        pages.append(page)
    }
}

private actor MermaidPoolSignal {
    private var fired = false
    private var waiter: CheckedContinuation<Void, Never>?

    func wait() async {
        if fired {
            return
        }
        await withCheckedContinuation { waiter = $0 }
    }

    func fire() {
        fired = true
        waiter?.resume()
        waiter = nil
    }
}
