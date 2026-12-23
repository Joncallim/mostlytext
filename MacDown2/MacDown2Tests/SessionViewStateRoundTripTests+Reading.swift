import AppKit
import AppSettings
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    @Test func firstLineSurvivesTwoLaunchesWithAnOlderPixelFallback() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = (0 ..< 100).map { String(format: "## Section %04d\r\n\r\n", $0) }.joined()
        let url = directory.appendingPathComponent("top.md")
        try Data(source.utf8).write(to: url)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let document = try FileDocument(fileURL: url, recoveryBuffer: recovery).load()
        let id = UUID()
        let record = TabRecord(
            id: id, fileURL: url, documentRecoveryEpoch: document.recoveryEpoch,
            cursorPosition: 410, selectionLength: 2, scrollOffset: 1500,
            previewLayout: .previewOnly, baseSHA256: document.baselineSHA256
        )
        var sessions = MemorySessionStore()
        sessions.session = WorkspaceSession(tabs: [record], activeTabID: id)
        sessions.workspaceState.previewReadingPositions[id] = try PreviewReadingPosition(
            recoveryEpoch: document.recoveryEpoch, sourceSHA256: #require(document.baselineSHA256), line: 1
        )
        for showEditor in [false, true] {
            let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
            let mounted = try await relaunch(in: coordinator)
            defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
            let controller = mounted.fixture.controller
            let editor = try #require(controller.editorStore.existingSystem(for: id.uuidString))
            try await requireAlignedViewport(in: mounted, editor: editor, minimum: -1, previewSection: 0)
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == 0)
            if showEditor {
                controller.model.tabStore.setPreviewLayout(.split(fraction: 0.5), for: id)
                try await requireAlignedViewport(in: mounted, editor: editor, minimum: -1)
                #expect(editor.topVisibleUTF16Offset == 0)
                #expect(editor.selectedRange == NSRange(location: 410, length: 2))
            } else {
                await coordinator.cancelAndDrainScheduledSessionSaveForTermination()
                try #require(await coordinator.saveSessionResult().persisted)
                #expect(sessions.workspaceState.previewReadingPositions[id]?.line == 1)
                let next = MemorySessionStore()
                next.session = sessions.session
                next.workspaceState.previewReadingPositions = sessions.workspaceState.previewReadingPositions
                sessions = next
            }
        }
        #expect(try Data(contentsOf: url) == Data(source.utf8))
    }

    @Test func optionalReadingPositionsCannotExhaustInstallationAdmission() throws {
        let app = "app.mostlytext.tests.app.\(UUID().uuidString)"
        let workspace = "app.mostlytext.tests.workspace.\(UUID().uuidString)"
        let publisher = try InstallationPreferencesPublisher(applicationDomain: app, workspaceDomain: workspace)
        let defaults = try #require(UserDefaults(suiteName: workspace))
        defer {
            defaults.removePersistentDomain(forName: workspace)
            defaults.removePersistentDomain(forName: workspace + ".reading")
        }
        var store = try #require(WorkspaceStateStore(workspaceDomain: workspace))
        store.sidebarVisible = false
        let initial = try publisher.snapshot().digests
        let hint = PreviewReadingPosition(
            recoveryEpoch: UUID(),
            sourceSHA256: String(repeating: "0", count: 64),
            line: 2
        )
        let hints = Dictionary(uniqueKeysWithValues: (0 ..< 4600).map { _ in (UUID(), hint) })
        store.previewReadingPositions = hints
        #expect(store.previewReadingPositions == hints)
        let after = try publisher.snapshot().digests
        #expect(after == initial)
        let reading = try #require(UserDefaults(suiteName: workspace + ".reading"))
        reading.set(Data(repeating: 0, count: 1_048_577), forKey: "previewReadingPositionsV1")
        #expect(store.previewReadingPositions.isEmpty)
        #expect(try publisher.snapshot().digests == initial)
        #expect(!store.sidebarVisible)
        defaults.set(Data(repeating: 0, count: 1_048_577), forKey: "unknown")
        #expect(throws: LegacyPreferenceSnapshotError.tooLarge) { try publisher.snapshot() }
    }
}
