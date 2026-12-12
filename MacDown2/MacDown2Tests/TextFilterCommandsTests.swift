import Combine
import Foundation
@testable import MacDown2
import Testing
import TextFilters
import TextSearch

@MainActor
@Suite("Commands menu catalog")
struct TextFilterCommandsTests {
    @Test func refreshPublishesExamplesPermissionChangesAndRemovalFromTheSameCatalog() throws {
        let directory = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let scripts = directory.appendingPathComponent("Commands", isDirectory: true)
        let events = ScriptEvents()
        let catalog = TextFilterMenuCatalog { _ in events }
        defer { catalog.stop() }
        catalog.start(in: scripts)
        #expect(catalog.commands.isEmpty)

        var publications = 0
        let subscription = catalog.$commands.dropFirst().sink { _ in publications += 1 }
        defer { subscription.cancel() }

        let added = BundledExampleScripts.install(into: scripts)
        #expect(added.installedCount == 2)
        #expect(!added.hadFailure)
        catalog.refresh()
        #expect(catalog.commands.map(\.id) == ["sort_lines.sh", "uppercase_selection.sh"])

        let script = try makeScript(in: scripts)
        catalog.refresh()
        #expect(publications == 1, "An unchanged visible list does not rebuild the menu")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        catalog.refresh()
        #expect(catalog.commands.map(\.id) == ["refresh_probe.sh", "sort_lines.sh", "uppercase_selection.sh"])
        let displayed = try #require(catalog.commands.first { $0.id == "refresh_probe.sh" })
        #expect(catalog.isStillAvailable(displayed))
        try FileManager.default.removeItem(at: script)
        #expect(!catalog.isStillAvailable(displayed), "The displayed row can outlive filesystem admission")
        #expect(catalog.commands.map(\.id) == ["sort_lines.sh", "uppercase_selection.sh"])
        #expect(publications == 3)
    }

    @Test(.timeLimit(.minutes(1))) func backgroundEventsAndRootReplacementPublishThroughTheSameCatalog() async throws {
        let directory = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let scripts = directory.appendingPathComponent("Commands", isDirectory: true)
        var sources: [ScriptEvents] = []
        let catalog = TextFilterMenuCatalog { path in
            #expect(path == scripts)
            let events = ScriptEvents()
            sources.append(events)
            return events
        }
        defer { catalog.stop() }
        catalog.start(in: scripts)

        let published = AsyncStream<[String]>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let subscription = catalog.$commands.dropFirst().sink { published.continuation.yield($0.map(\.id)) }
        defer {
            subscription.cancel()
            published.continuation.finish()
        }
        var updates = published.stream.makeAsyncIterator()

        let script = try makeScript(in: scripts)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let first = try #require(sources.first)
        first.continuation.yield(.changed)
        #expect(await updates.next() == ["refresh_probe.sh"])

        try FileManager.default.removeItem(at: scripts)
        first.continuation.yield(.rootChanged)
        #expect(await updates.next() == [])
        #expect(sources.count == 2)
        let yieldAfterReplacement = first.continuation.yield(.changed)
        guard case .terminated = yieldAfterReplacement else {
            Issue.record("The old event source remained active after root replacement")
            return
        }

        let replacement = try makeScript(in: scripts)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: replacement.path)
        let second = try #require(sources.last)
        second.continuation.yield(.changed)
        #expect(await updates.next() == ["refresh_probe.sh"])
        catalog.stop()
        try FileManager.default.removeItem(at: replacement)
        catalog.refresh()
        #expect(catalog.commands.map(\.id) == ["refresh_probe.sh"])
        if case .terminated = second.continuation.yield(.changed) {
            return
        }
        Issue.record("The replacement event source remained active after catalog shutdown")
    }

    private func makeScript(in directory: URL) throws -> URL {
        let script = directory.appendingPathComponent("refresh_probe.sh")
        try "#!/bin/sh\nexit 1\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: script.path)
        return script
    }
}

private struct ScriptEvents: WorkspaceEventSource {
    let events: AsyncStream<WorkspaceFileChange>
    let continuation: AsyncStream<WorkspaceFileChange>.Continuation

    init() {
        (events, continuation) = AsyncStream<WorkspaceFileChange>.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    func cancel() {
        continuation.finish()
    }
}
