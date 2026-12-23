import ExportService
import FileCore
import Foundation
@testable import MacDown2
import MarkdownEngine
import Testing
import Themes

@MainActor
@Suite("Ordinary export resource access")
struct OrdinaryExportResourceAccessTests {
    @Test func resourceDirectoryOpenRunsAwayFromTheMainThread() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ordinary-export-open-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let observed = ResourceOpenThreadObservation()
        let document = FileDocument(
            fileURL: directory.appendingPathComponent("source.md"), text: "# Frozen source"
        )

        let snapshot = await OrdinaryExportSnapshot(
            document: document, theme: BundledThemes.light, parseOptions: .default,
            openResourceAccess: { root in
                observed.recordCurrentThread()
                return try? ExportResourceAccess(openingDirectory: root)
            }
        )

        #expect(observed.openedOffMainThread)
        #expect(snapshot.resourceAccess != nil)
        #expect(snapshot.text == "# Frozen source")
        #expect(snapshot.documentURL == document.fileURL)
    }
}

private final class ResourceOpenThreadObservation: @unchecked Sendable {
    private let lock = NSLock()
    private var openedOffMain = false

    func recordCurrentThread() {
        lock.withLock { openedOffMain = !Thread.isMainThread }
    }

    var openedOffMainThread: Bool {
        lock.withLock { openedOffMain }
    }
}

extension OrdinaryExportSnapshotTests {
    @Test(arguments: [false, true])
    func replacingTheApprovedDestinationWhileOpeningSourceResourcesIsRefused(existing: Bool) async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let output = fixture.outputURL
        let external = Data("new destination fixture".utf8)
        if existing {
            try Data("initial".utf8).write(to: output)
        }
        let parser = GatedExportParseExecutor(holdFirst: false)
        let accepted = try fixture.exporter.acceptExport(
            document: FileDocument(fileURL: fixture.directory.appendingPathComponent("source.md"), text: "# Source"),
            selection: .init(url: output, format: .standaloneHTML, style: .embedded),
            publicationLease: ExportLifetimeLease()
        )

        await #expect(throws: ExportError.self) {
            try await fixture.exporter.exportAcceptedDocument(
                accepted, engine: parser, openResourceAccess: { root in
                    do { try external.write(to: output, options: .atomic) } catch { Issue.record(error) }
                    return try? ExportResourceAccess(openingDirectory: root)
                }
            )
        }
        #expect(await parser.callsSnapshot().isEmpty)
        let data = try Data(contentsOf: output)
        #expect(data == external)
    }
}
