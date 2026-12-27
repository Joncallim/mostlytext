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
    @Test(arguments: [false, true], ExportFormatOption.allCases)
    func replacingTheApprovedDestinationWhileOpeningSourceResourcesIsRefused(
        existing: Bool, format: ExportFormatOption
    ) async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let output = fixture.outputURL.deletingPathExtension().appendingPathExtension(format.fileExtension)
        let assets = fixture.directory.appendingPathComponent("result.assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: false)
        let stylesheet = Data("/* unchanged */".utf8)
        let name = ExportResourceIdentity(bytes: stylesheet, mimeType: "text/css").fileName
        let companion = assets.appendingPathComponent(name)
        try stylesheet.write(to: companion)
        let external = Data("new destination fixture".utf8)
        if existing {
            try Data("initial".utf8).write(to: output)
        }
        let parser = GatedExportParseExecutor(holdFirst: false)
        let accepted = try fixture.exporter.acceptExport(
            document: FileDocument(fileURL: fixture.directory.appendingPathComponent("source.md"), text: "# Source"),
            selection: .init(url: output, format: format, style: format == .standaloneHTML ? .linked : .embedded),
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
        #expect(try Data(contentsOf: companion) == stylesheet)
        #expect(try FileManager.default.contentsOfDirectory(atPath: assets.path) == [name])
        // The rejected operation must release the registration.
        fixture.exporter.documentProtections.documentsWillPublish(urls: [output], identities: [])
        try accepted.publicationLease.checkActive()
    }

    @Test func documentPublishedOnlyDuringDirectoryOpenStillRevokesTheExport() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let original = Data("incoming".utf8)
        let output = fixture.outputURL
        try original.write(to: output)
        let parser = GatedExportParseExecutor(holdFirst: false)
        let exporter = fixture.exporter
        let accepted = try exporter.acceptExport(
            document: FileDocument(fileURL: fixture.directory.appendingPathComponent("source.md"), text: "# Source"),
            selection: .init(url: output, format: .standaloneHTML, style: .embedded),
            publicationLease: ExportLifetimeLease()
        )
        let signal = DispatchSemaphore(value: 0)
        await #expect(throws: CancellationError.self) {
            try await exporter.exportAcceptedDocument(accepted, engine: parser, openResourceAccess: { root in
                Task { @MainActor in
                    exporter.documentProtections.documentsWillPublish(urls: [output], identities: [])
                    signal.signal()
                }
                #expect(signal.wait(timeout: .now() + 5) == .success)
                return try? ExportResourceAccess(openingDirectory: root)
            })
        }
        #expect(await parser.callsSnapshot().isEmpty)
        #expect(try Data(contentsOf: output) == original)
        let fresh = try exporter.acceptExport(
            document: accepted.document, selection: accepted.selection, publicationLease: ExportLifetimeLease()
        )
        let result = try await exporter.exportAcceptedDocument(fresh, engine: parser)
        #expect(result.primaryFile == output)
        #expect(await !((parser.callsSnapshot()).isEmpty))
        #expect(try String(contentsOf: output, encoding: .utf8).contains("Source"))
    }
}

extension OrdinaryExportSnapshotTests {
    @Test func differentDirectoryAtTheOriginalPathCannotSupplyImages() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let parent = fixture.directory.appendingPathComponent("source", isDirectory: true)
        let old = fixture.directory.appendingPathComponent("original", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        let file = parent.appendingPathComponent("draft.md")
        let image = parent.appendingPathComponent("photo.png")
        let markdown = Data("![source](photo.png)".utf8)
        try markdown.write(to: file)
        try Data([1]).write(to: image)
        let document = try FileDocument(fileURL: file, recoveryBuffer: fixture.coordinator.recoveryBuffer).load()
        let parser = GatedExportParseExecutor(holdFirst: false)
        let accepted = try fixture.exporter.acceptExport(
            document: document,
            selection: .init(url: fixture.outputURL, format: .standaloneHTML, style: .embedded),
            publicationLease: ExportLifetimeLease()
        )
        await #expect(throws: ExportError.self) {
            try await fixture.exporter.exportAcceptedDocument(accepted, engine: parser, openResourceAccess: { root in
                do {
                    try FileManager.default.moveItem(at: parent, to: old)
                    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
                    // Even the same physical Markdown file cannot grant the replacement parent.
                    try FileManager.default.linkItem(at: old.appendingPathComponent("draft.md"), to: file)
                    try Data([2]).write(to: image)
                } catch { Issue.record(error) }
                return try? ExportResourceAccess(openingDirectory: root)
            })
        }
        #expect(await parser.callsSnapshot().isEmpty)
        #expect(try Data(contentsOf: image) == Data([2]))
        #expect(try Data(contentsOf: old.appendingPathComponent("photo.png")) == Data([1]))
        #expect(try Data(contentsOf: file) == markdown)
        try checkNoPublication(in: fixture)
        fixture.exporter.documentProtections.documentsWillPublish(urls: [fixture.outputURL], identities: [])
        try accepted.publicationLease.checkActive()
    }

    @Test(arguments: [true, false])
    func saveAsOrFolderReplacementBeforeAcquisitionRevokesTheExport(saveAs: Bool) async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let source = fixture.directory.appendingPathComponent("source.md")
        let copy = fixture.directory.appendingPathComponent("second.md")
        let contents = Data("# Saved source".utf8)
        try contents.write(to: source)
        let original = try await FileDocument.create(
            fileURL: source, recoveryBuffer: fixture.coordinator.recoveryBuffer
        ).load()
        let model = fixture.coordinator.makeWindowModel()
        model.tabStore.newTab(document: original)
        let owner = fixture.coordinator.makeWindowController(model: model)
        fixture.coordinator.controllers = [owner]
        defer { fixture.coordinator.removeController(owner); owner.close() }
        let origin = try #require(OrdinaryExportOrigin.capture(controller: owner))
        try await origin.prepareForPanel()
        let accepted = try fixture.exporter.acceptExport(
            origin: origin, selection: .init(url: fixture.outputURL, format: .standaloneHTML, style: .embedded)
        )
        let parser = GatedExportParseExecutor(holdFirst: false)
        let signal = DispatchSemaphore(value: 0)
        await #expect(throws: CancellationError.self) {
            try await fixture.exporter.exportAcceptedDocument(accepted, engine: parser, openResourceAccess: { root in
                Task { @MainActor in
                    if saveAs {
                        await model.saveAs(to: copy, expecting: original)
                    } else {
                        model.setFolderRoot(root)
                    }
                    signal.signal()
                }
                #expect(signal.wait(timeout: .now() + 10) == .success)
                return try? ExportResourceAccess(openingDirectory: root)
            })
        }
        #expect(model.activeDocument?.fileURL == (saveAs ? copy : source))
        #expect(try Data(contentsOf: source) == contents)
        if saveAs {
            #expect(try Data(contentsOf: copy) == contents)
        } else {
            #expect(model.folderURL == source.deletingLastPathComponent())
        }
        #expect(await parser.callsSnapshot().isEmpty)
        try checkNoPublication(in: fixture)
    }

    @Test func changingFoldersWhileObservingTheParentStopsPanelPresentation() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let model = fixture.coordinator.makeWindowModel()
        model.tabStore.newTab(document: FileDocument(
            text: "# Unsaved", recoveryBuffer: fixture.coordinator.recoveryBuffer
        ))
        let owner = fixture.coordinator.makeWindowController(model: model)
        fixture.coordinator.controllers = [owner]
        defer { fixture.coordinator.removeController(owner); owner.close() }
        let origin = try #require(OrdinaryExportOrigin.capture(controller: owner))
        let folder = fixture.directory
        let signal = DispatchSemaphore(value: 0)
        await #expect(throws: CancellationError.self) {
            try await origin.prepareForPanel { url in
                Task { @MainActor in
                    model.setFolderRoot(folder)
                    signal.signal()
                }
                #expect(signal.wait(timeout: .now() + 10) == .success)
                return .init(observingParentOf: url)
            }
        }
        #expect(model.folderURL == folder)
        #expect(throws: CancellationError.self) { try origin.observedDirectory() }
        try checkNoPublication(in: fixture)
    }

    @Test func sourceDirectoryIsBoundBeforePanelApproval() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let parent = fixture.directory.appendingPathComponent("current", isDirectory: true)
        let original = fixture.directory.appendingPathComponent("original", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        let source = parent.appendingPathComponent("draft.md")
        try Data("![image](photo.png)".utf8).write(to: source)
        try Data([1]).write(to: parent.appendingPathComponent("photo.png"))
        let loaded = try await FileDocument.create(
            fileURL: source, recoveryBuffer: fixture.coordinator.recoveryBuffer
        ).load()
        let model = fixture.coordinator.makeWindowModel()
        model.tabStore.newTab(document: loaded)
        let owner = fixture.coordinator.makeWindowController(model: model)
        fixture.coordinator.controllers = [owner]
        defer { fixture.coordinator.removeController(owner); owner.close() }
        let origin = try #require(OrdinaryExportOrigin.capture(controller: owner))
        let observed = ResourceOpenThreadObservation()
        try await origin.prepareForPanel { url in
            observed.recordCurrentThread()
            return .init(observingParentOf: url)
        }
        #expect(observed.openedOffMainThread)
        await #expect(throws: CancellationError.self) { try await origin.prepareForPanel() }
        try FileManager.default.moveItem(at: parent, to: original)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        try FileManager.default.linkItem(at: original.appendingPathComponent("draft.md"), to: source)
        try Data([2]).write(to: parent.appendingPathComponent("photo.png"))
        let parser = GatedExportParseExecutor(holdFirst: false)
        let accepted = try fixture.exporter.acceptExport(
            origin: origin, selection: .init(url: fixture.outputURL, format: .standaloneHTML, style: .embedded)
        )
        await #expect(throws: ExportError.self) {
            try await fixture.exporter.exportAcceptedDocument(accepted, engine: parser)
        }
        #expect(await parser.callsSnapshot().isEmpty)
        try checkNoPublication(in: fixture)
    }

    private func checkNoPublication(in fixture: Fixture) throws {
        let assets = fixture.outputURL.deletingPathExtension().appendingPathExtension("assets")
        #expect(!FileManager.default.fileExists(atPath: fixture.outputURL.path))
        if FileManager.default.fileExists(atPath: assets.path) {
            let names = try FileManager.default.contentsOfDirectory(atPath: assets.path)
            for name in names where name.hasSuffix(".png") {
                let bytes = try Data(contentsOf: assets.appendingPathComponent(name))
                #expect(bytes != Data([2]))
            }
            #expect(names.isEmpty)
        }
    }
}
