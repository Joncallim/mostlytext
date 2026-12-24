import AppSettings
import EditorCore
import FileCore
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import Testing
import Themes
import Workspace

@MainActor
struct WindowCoordinatorSaveAsPublicationTests {
    @Test func saveAsRetryPublishesDestinationThroughItsOwnPendingAction() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sourceURL = directory.appendingPathComponent("source.md")
        let destinationURL = directory.appendingPathComponent("destination.md")
        try "disk".write(to: sourceURL, atomically: true, encoding: .utf8)

        let sessions = ToggleSessionStore()
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let preferences = FileTreePreferences.isolated()
        let coordinator = WindowCoordinator(
            sessionStore: sessions,
            recoveryBuffer: recovery,
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: AppSettingsModel(),
            workspaceStateStore: TestWorkspaceStateStore()
        )
        let panel = FakeFilePanelProvider()
        panel.nextSaveURL = destinationURL
        let model = coordinator.makeWindowModel(panel: panel)
        let document = try FileDocument(fileURL: sourceURL, recoveryBuffer: recovery).load().updatingText("draft")
        model.tabStore.newTab(document: document)
        let controller = WindowController(
            model: model,
            coordinator: coordinator,
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences
        )
        coordinator.controllers = [controller]

        await model.saveAs()
        #expect(model.hasPendingRecoveryCleanup)
        #expect(sessions.loadSession() == nil)

        sessions.acceptsWrites = true
        await model.retryRecoveryCleanup()

        #expect(!model.hasPendingRecoveryCleanup)
        #expect(sessions.loadSession()?.tabs.first?.fileURL == destinationURL.standardizedFileURL)
    }

    @Test(arguments: [false, true])
    func saveAsAfterRefusedPublicationDoesNotOrphanThePreviousDestination(edited: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        let second = fixture.url("B")
        let final = fixture.url("C")
        try await model.saveAs(to: second, expecting: #require(model.activeDocument))
        try #require(model.hasPendingRecoveryCleanup)
        try #require(fixture.coordinator.hasPendingSaveAsDestination(second))

        let text = edited ? "changed on B e\u{301}\r\n" : WindowSessionFixture.draft
        if edited {
            model.tabStore.updateActiveDocument { $0.edited(text: text) }
        }
        fixture.sessions.acceptsWrites = true
        try await model.saveAs(to: final, expecting: #require(model.activeDocument))
        #expect(try Data(contentsOf: final) == Data(text.utf8))
        #expect(model.activeDocument?.fileURL == final)
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(!fixture.coordinator.hasPendingSaveAsDestination(second))
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == final)

        let later = "after C \u{212B}\r\n"
        model.tabStore.updateActiveDocument { $0.edited(text: later) }
        let result = await fixture.coordinator.saveSessionResult()
        #expect(result.persisted)
        try await fixture.expectRestoredDraft(later)
        await model.save()
        #expect(try Data(contentsOf: final) == Data(later.utf8))
        model.requestCloseDocument()
        #expect(model.activeDocument == nil)
    }

    @Test(arguments: [false, true])
    func twoWindowsCanCompleteIndependentSaveAsPublications(refuseBoth: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let first = try fixture.openDraft("A")
        let other = try fixture.openDraft("X")
        let second = fixture.url("B")
        let final = fixture.url("Y")

        try await first.saveAs(to: second, expecting: #require(first.activeDocument))
        try #require(first.hasPendingRecoveryCleanup)
        fixture.sessions.acceptsWrites = !refuseBoth
        try await other.saveAs(to: final, expecting: #require(other.activeDocument))
        try #require(other.activeDocument?.fileURL == final)
        #expect(other.hasPendingRecoveryCleanup == refuseBoth)
        #expect(first.hasPendingRecoveryCleanup)
        fixture.sessions.acceptsWrites = true
        if refuseBoth {
            await other.retryRecoveryCleanup()
        }
        await first.retryRecoveryCleanup()
        #expect(!other.hasPendingRecoveryCleanup)
        #expect(!first.hasPendingRecoveryCleanup)
        #expect(!fixture.coordinator.hasPendingSaveAsDestination(second))
        #expect(!fixture.coordinator.hasPendingSaveAsDestination(final))
        let published = fixture.sessions.loadSession()?.tabs.compactMap(\.fileURL) ?? []
        #expect(Set(published) == [second, final])
        first.requestCloseDocument()
        other.requestCloseDocument()
        #expect(first.activeDocument == nil)
        #expect(other.activeDocument == nil)
    }

    @Test(arguments: [false, true])
    func finderMoveKeepsTheDraftReachableFromTheLastVerifiedWindowSession(refuse: Bool) async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        let source = try #require(model.activeDocument)
        fixture.sessions.acceptsWrites = true
        let initial = await fixture.coordinator.saveSessionResult()
        try #require(initial.persisted)
        try #require(fixture.sessions.loadSession()?.tabs.first?.fileURL == source.fileURL)
        fixture.sessions.acceptsWrites = !refuse
        let destination = fixture.url("B")
        try await fixture.move(model, to: destination)
        let moved = try #require(model.activeDocument)
        #expect(moved.fileURL == destination)
        #expect(fixture.sessions.attemptedURLs.contains(destination))
        #expect(moved.text.isExactlyEqual(to: WindowSessionFixture.draft))
        #expect(try Data(contentsOf: destination) == Data("disk".utf8))
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == (refuse ? source.fileURL : destination))
        let redirects = try await moved.recoveryBuffer.pendingMigrations()
        #expect(redirects.contains { $0.sourceDocumentID == source.id } == refuse)
        try await fixture.expectRestoredDraft(WindowSessionFixture.draft)
    }

    @Test func finderMoveCanFollowARefusedSaveAsOnceTheSessionIsWritable() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        let second = fixture.url("B")
        let final = fixture.url("C")
        try await model.saveAs(to: second, expecting: #require(model.activeDocument))
        try #require(model.hasPendingRecoveryCleanup)
        fixture.sessions.acceptsWrites = true
        try await fixture.move(model, to: final)
        #expect(model.activeDocument?.fileURL == final)
        #expect(!model.hasPendingRecoveryCleanup)
        #expect(!fixture.coordinator.hasPendingSaveAsDestination(second))
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == final)
        #expect(try Data(contentsOf: final) == Data(WindowSessionFixture.draft.utf8))
        model.requestCloseDocument()
        #expect(model.activeDocument == nil)
    }

    @Test func anotherSaveAsCannotSkipAnUnwritableSessionOrLoseAnEdit() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        fixture.sessions.acceptsWrites = true
        try #require(await fixture.coordinator.saveSession())
        let second = fixture.url("B")
        let final = fixture.url("C")
        fixture.sessions.acceptsWrites = false
        try await model.saveAs(to: second, expecting: #require(model.activeDocument))
        try #require(model.hasPendingRecoveryCleanup)
        let latest = "still on B e\u{301}\r\n"
        model.tabStore.updateActiveDocument { $0.edited(text: latest) }
        let current = try #require(model.activeDocument)
        await model.saveAs(to: final, expecting: current)

        #expect(!FileManager.default.fileExists(atPath: final.path))
        #expect(model.activeDocument?.recoveryEpoch == current.recoveryEpoch)
        #expect(model.hasPendingRecoveryCleanup)
        #expect(fixture.coordinator.hasPendingSaveAsDestination(second))
        try await fixture.expectRestoredDraft(latest)
        fixture.sessions.acceptsWrites = true
        await model.saveAs(to: final, expecting: current)
        #expect(try Data(contentsOf: final) == Data(latest.utf8))
        #expect(!model.hasPendingRecoveryCleanup)
    }

    @Test func aWindowRemovedDuringMovePublicationCannotAcknowledgeTheRedirect() async throws {
        let fixture = try WindowSessionFixture()
        defer { fixture.finish() }
        let model = try fixture.openDraft("A")
        let source = try #require(model.activeDocument)
        fixture.sessions.acceptsWrites = true
        try #require(await fixture.coordinator.saveSession())
        let owner = try #require(fixture.coordinator.controllers.first)
        defer { owner.close() }
        fixture.coordinator.afterSessionRecoveryPersisted = { [weak coordinator = fixture.coordinator] in
            coordinator?.afterSessionRecoveryPersisted = nil
            coordinator?.controllers.removeAll()
        }
        try await fixture.move(model, to: fixture.url("B"))
        #expect(fixture.coordinator.controllers.isEmpty)
        let redirects = try await source.recoveryBuffer.pendingMigrations()
        #expect(redirects.contains { $0.sourceDocumentID == source.id })
        #expect(fixture.sessions.loadSession()?.tabs.first?.fileURL == source.fileURL)
        try await fixture.expectRestoredDraft(WindowSessionFixture.draft)
    }

    @Test func saveSessionReportsFailureWhenNoControllerCanOwnAnUnverifiedPublication() async {
        let sessions = ToggleSessionStore()
        let preferences = FileTreePreferences.isolated()
        let coordinator = WindowCoordinator(
            sessionStore: sessions,
            recoveryBuffer: .isolatedForTest(),
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: AppSettingsModel(),
            workspaceStateStore: TestWorkspaceStateStore()
        )

        let result = await coordinator.saveSessionResult()
        if case .sessionPublicationFailed = result {
        } else {
            Issue.record("Expected an explicit session-publication failure")
        }
        #expect(!result.persisted)
    }
}

@MainActor
private final class ToggleSessionStore: WorkspaceSessionStoring {
    var acceptsWrites = false
    private(set) var attemptedURLs: [URL] = []
    private var storedSession: WorkspaceSession?

    func loadSession() -> WorkspaceSession? {
        storedSession
    }

    func saveSession(_ session: WorkspaceSession) {
        attemptedURLs += session.tabs.compactMap(\.fileURL)
        guard acceptsWrites else { return }
        storedSession = session
    }
}

@MainActor
private struct WindowSessionFixture {
    static let draft = "local \u{212B} e\u{301}\r\n"
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let sessions = ToggleSessionStore()
    let coordinator: WindowCoordinator

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let preferences = FileTreePreferences.isolated()
        coordinator = WindowCoordinator(
            sessionStore: sessions,
            recoveryBuffer: RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery")),
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: AppSettingsModel(),
            workspaceStateStore: TestWorkspaceStateStore()
        )
    }

    func url(_ name: String) -> URL {
        directory.appendingPathComponent(name + ".md").standardizedFileURL
    }

    func openDraft(_ name: String) throws -> WorkspaceModel {
        let source = url(name)
        try "disk".write(to: source, atomically: true, encoding: .utf8)
        let model = coordinator.makeWindowModel(panel: FakeFilePanelProvider())
        let document = try FileDocument(fileURL: source, recoveryBuffer: coordinator.recoveryBuffer)
            .load().updatingText(Self.draft)
        model.tabStore.newTab(document: document)
        let owner = coordinator.makeWindowController(model: model)
        coordinator.controllers.append(owner)
        // Deliver the observation explicitly so the file watcher cannot race it.
        owner.externalFileController.dispose()
        return model
    }

    func move(_ model: WorkspaceModel, to destination: URL) async throws {
        let source = try #require(model.activeDocument)
        let url = try #require(source.fileURL)
        let observer = ExternalFileController(model: model, editorStore: EditorTextSystemStore(), identity: "move")
        defer { observer.dispose() }
        try FileManager.default.moveItem(at: url, to: destination)
        let snapshot = try source.fileStore.readSnapshot(from: destination)
        await observer.applyMove(snapshot, to: source, model: model)
    }

    func expectRestoredDraft(_ text: String) async throws {
        let saved = try #require(sessions.loadSession())
        let copy = ToggleSessionStore()
        copy.acceptsWrites = true
        copy.saveSession(saved)
        let restored = TabStore(
            sessionStore: copy,
            recoveryBuffer: RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        )
        await restored.restoreSessionIfNeeded()
        #expect(restored.activeDocument?.text.isExactlyEqual(to: text) == true)
    }

    func finish() {
        coordinator.saveTask?.cancel()
        for owner in coordinator.controllers {
            owner.close()
        }
        try? FileManager.default.removeItem(at: directory)
    }
}
