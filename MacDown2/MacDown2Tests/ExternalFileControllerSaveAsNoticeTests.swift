import EditorCore
@testable import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

@MainActor
struct ExternalFileControllerSaveAsNoticeTests {
    @MainActor private final class ObservationGate {
        private var handled = false
        private var waiter: CheckedContinuation<Void, Never>?

        func record() {
            handled = true
            waiter?.resume()
            waiter = nil
        }

        func wait() async {
            guard !handled else { return }
            await withCheckedContinuation { waiter = $0 }
        }
    }

    @Test func saveAsClearsTheUnavailableNoticeOnlyAfterTheNewBackingIsPublished() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("source.md")
        let destinationURL = directory.appendingPathComponent("saved-copy.md")
        try "original".write(to: sourceURL, atomically: true, encoding: .utf8)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let source = try FileDocument(fileURL: sourceURL, recoveryBuffer: recovery).load()
            .updatingText("local edit")
        let store = TabStore(
            sessionStore: WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json")),
            recoveryBuffer: recovery
        )
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store)
        let controller = ExternalFileController(
            model: model, editorStore: EditorTextSystemStore(), identity: "save-as-notice-test"
        )
        controller.boundURL = sourceURL.standardizedFileURL

        try FileManager.default.removeItem(at: sourceURL)
        controller.applyUnavailable(.missingOrMoved, to: source, model: model)
        #expect(controller.notice == .unavailable(.missingOrMoved))

        // A cancelled picker or a failed Save As leaves the original warning in place.
        controller.synchronize(with: model.activeDocument)
        #expect(controller.notice == .unavailable(.missingOrMoved))

        let unavailable = try #require(model.activeDocument)
        await model.saveAs(
            to: directory.appendingPathComponent("missing-parent/failed-copy.md"), expecting: unavailable
        )
        controller.synchronize(with: model.activeDocument)
        #expect(controller.notice == .unavailable(.missingOrMoved))
        #expect(model.activeDocument?.id == unavailable.id)

        await model.saveAs(to: destinationURL, expecting: unavailable)
        let saved = try #require(model.activeDocument)
        #expect(saved.fileURL == destinationURL.standardizedFileURL)
        #expect(saved.backingState == .available)
        #expect(try String(contentsOf: destinationURL, encoding: .utf8) == "local edit")

        controller.synchronize(with: saved)
        #expect(controller.notice == .none)
    }

    @Test func saveAsRetiresOnlyThePreviousConflictAndSnapshot() async throws {
        let helper = ExternalSourceFidelityTests()
        let fixture = try helper.fixture(original: "original\r\n")
        defer { fixture.close() }
        let controller = fixture.controller
        let model = fixture.model
        let destination = fixture.directory.appendingPathComponent("new.md")
        let local = "mine e\u{301}\r\n"
        model.tabStore.updateActiveDocument { $0.updatingText(local) }
        fixture.editor.textView.string = local
        fixture.editor.selectedRange = NSRange(location: 2, length: 2)
        try Data("theirs".utf8).write(to: fixture.url)
        let initial = try #require(model.activeDocument)
        let old = try initial.fileStore.readSnapshot(from: fixture.url)
        controller.handle(.available(old))
        try await helper.waitUntil("conflict at source") { controller.notice == .conflict }
        let conflict = try #require(model.activeDocument)
        await model.saveAs(to: fixture.directory.appendingPathComponent("missing/failed.md"), expecting: conflict)
        controller.synchronize(with: model.activeDocument)
        #expect(model.activeDocument?.state == .conflict)
        #expect(controller.notice == .conflict)
        #expect(controller.latestExternalSnapshot?.revision == old.revision)

        await model.saveAs(to: destination, expecting: conflict)
        let saved = try #require(model.activeDocument)
        try #require(saved.fileURL == destination && saved.state == .clean)
        controller.synchronize(with: saved)
        await controller.bindTask?.value
        #expect(controller.notice == .none)
        #expect(controller.latestExternalSnapshot == nil)
        #expect(try Data(contentsOf: fixture.url) == Data("theirs".utf8))
        #expect(try Data(contentsOf: destination) == Data(local.utf8))
        #expect(fixture.editor.selectedRange == NSRange(location: 2, length: 2))

        model.tabStore.updateActiveDocument { $0.updatingText("next edit") }
        fixture.editor.textView.string = "next edit"
        try Data("new disk".utf8).write(to: destination)
        let current = try saved.fileStore.readSnapshot(from: destination)
        controller.handle(.available(current))
        try await helper.waitUntil("conflict at destination") {
            controller.latestExternalSnapshot?.revision == current.revision && controller.notice == .conflict
        }
        #expect(model.activeDocument?.state == .conflict)
        #expect(fixture.editor.textView.string == "next edit")
    }

    @Test(arguments: [true, false])
    func identicalReturningBytesRetireTheObsoleteDecision(conflict: Bool) async throws {
        let helper = ExternalSourceFidelityTests()
        let mine = "recovered\r\ne\u{301}"
        let fixture = try helper.fixture(original: "initial")
        defer { fixture.close() }
        fixture.model.tabStore.updateActiveDocument { $0.updatingText(mine) }
        fixture.editor.textView.string = mine
        fixture.editor.selectedRange = NSRange(location: 2, length: 4)
        let controller = fixture.controller
        let document = try #require(fixture.model.activeDocument)
        if conflict {
            try Data("external".utf8).write(to: fixture.url)
            try controller.handle(.available(document.fileStore.readSnapshot(from: fixture.url)))
            try await helper.waitUntil("disk conflict") { controller.notice == .conflict }
        } else {
            try FileManager.default.removeItem(at: fixture.url)
            let expected = try #require(document.fileURL)
            let result = await DocumentFileProbe().observe(
                expectedURL: expected, priorFileObjectID: document.lastKnownRevision?.fileObjectID,
                decoding: document.encoding.decodingPolicy
            )
            try #require(result == .missing(expected))
            controller.handle(result)
            try await helper.waitUntil("missing file") {
                fixture.model.activeDocument?.backingState == .unavailable(.missingOrMoved)
            }
            #expect(controller.notice == .unavailable(.missingOrMoved))
        }
        try Data(mine.utf8).write(to: fixture.url)
        try controller.handle(.available(document.fileStore.readSnapshot(from: fixture.url)))
        try await helper.waitUntil("same local bytes return") { fixture.model.activeDocument?.state == .clean }
        #expect(controller.notice == .none)
        #expect(controller.latestExternalSnapshot == nil)
        #expect(fixture.model.activeDocument?.backingState == .available)
        #expect(fixture.model.activeDocument?.pendingExternalRevision == nil)
        #expect(fixture.editor.text.isExactlyEqual(to: mine))
        #expect(fixture.editor.selectedRange == NSRange(location: 2, length: 4))
        #expect(try Data(contentsOf: fixture.url) == Data(mine.utf8))
    }

    @Test(arguments: [false, true])
    func saveAsWhileTheOriginalDiskObservationIsQueued(replaced: Bool) async throws {
        let bytes = Data("## aHeading\r\n".utf8)
        let fixture = try ExternalSourceFidelityTests().fixture(original: "## aHeading\r\n")
        defer { fixture.close() }
        let model = fixture.model
        let controller = fixture.controller
        let destination = fixture.directory.appendingPathComponent("after.md")
        let draft = "## Heading\r\n"
        model.tabStore.updateActiveDocument { $0.updatingText(draft) }
        fixture.editor.textView.string = draft
        let captured = try #require(model.activeDocument)
        let admission = try #require(model.reserveSaveAs(for: captured))
        defer { model.finishSaveAs(admission) }
        if replaced {
            try bytes.write(to: fixture.url, options: .atomic)
        }
        let snapshot = try captured.fileStore.readSnapshot(from: fixture.url)
        try #require((captured.lastKnownRevision != snapshot.revision) == replaced)
        let gate = ObservationGate()
        controller.afterObservationContextHandled = { _ in gate.record() }
        let request = await controller.monitor.currentRequestGeneration()
        controller.handle(DocumentFileObservationContext(
            observation: .available(snapshot), bindingGeneration: controller.lifecycleGeneration,
            requestGeneration: request, expectedURL: fixture.url
        ))
        await gate.wait()
        let observed = try #require(model.activeDocument)
        #expect(observed.lastKnownRevision == snapshot.revision)
        #expect((observed.mutationGeneration != captured.mutationGeneration) == replaced)
        #expect(model.isAdmittedSaveAsCurrent(admission, for: captured) == !replaced)
        await model.saveAs(to: destination, expecting: captured, admission: admission)
        let expected = replaced ? captured.fileURL : destination
        #expect(model.activeDocument?.fileURL?.standardizedFileURL == expected?.standardizedFileURL)
        #expect(model.activeDocument?.state == (replaced ? .dirty : .clean))
        #expect(fixture.editor.textView.string.utf8.elementsEqual(draft.utf8))
        #expect(try Data(contentsOf: fixture.url) == bytes)
        if replaced {
            #expect(!FileManager.default.fileExists(atPath: destination.path))
        } else {
            try #require(FileManager.default.fileExists(atPath: destination.path))
            #expect(try Data(contentsOf: destination) == Data(draft.utf8))
        }
    }

    @Test func queuedSourceObservationCannotInvalidateTheSaveAsDestination() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourceURL = directory.appendingPathComponent("source.md")
        let destinationURL = directory.appendingPathComponent("recovered.md")
        try "original".write(to: sourceURL, atomically: true, encoding: .utf8)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let source = try FileDocument(fileURL: sourceURL, recoveryBuffer: recovery).load()
            .updatingText("local edit")
        let store = TabStore(
            sessionStore: WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json")),
            recoveryBuffer: recovery
        )
        store.newTab(document: source)
        let model = WorkspaceModel(tabStore: store)
        let controller = ExternalFileController(
            model: model, editorStore: EditorTextSystemStore(), identity: "save-as-observation-race-test"
        )
        controller.boundURL = sourceURL.standardizedFileURL

        controller.applyUnavailable(.notRegularFile, to: source, model: model)
        let unavailable = try #require(model.activeDocument)
        await model.saveAs(to: destinationURL, expecting: unavailable)
        let saved = try #require(model.activeDocument)
        #expect(saved.fileURL == destinationURL.standardizedFileURL)
        #expect(saved.backingState == .available)

        let gate = ObservationGate()
        controller.afterObservationContextHandled = { _ in gate.record() }
        let requestGeneration = await controller.monitor.currentRequestGeneration()
        controller.handle(
            DocumentFileObservationContext(
                observation: .unavailable(sourceURL.standardizedFileURL, .notRegularFile),
                bindingGeneration: controller.lifecycleGeneration,
                requestGeneration: requestGeneration,
                expectedURL: sourceURL.standardizedFileURL
            )
        )
        await gate.wait()

        let current = try #require(model.activeDocument)
        #expect(current.fileURL == destinationURL.standardizedFileURL)
        #expect(current.backingState == .available)
        controller.synchronize(with: current)
        #expect(controller.notice == .none)
    }
}

extension DocumentWindowSettingsTests {
    @Test(arguments: [false, true])
    func newDocumentStillProtectsComposedTextAfterFirstSave(addAsTab: Bool) async throws {
        let domain = "delayed-editor-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let first = coordinator.makeWindowModel()
        first.tabStore.newTab(document: FileDocument(text: "Host", recoveryBuffer: coordinator.recoveryBuffer))
        let host = coordinator.makeWindowController(model: first)
        coordinator.addController(host, addingAsTab: false)
        let original = "First\r\n"
        coordinator.newDocument(addAsTab: addAsTab, relativeTo: host.window, initialText: original)
        let owner = try #require(coordinator.controllers.first { $0 !== host })
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        let tab = try #require(owner.model.tabStore.activeTab)
        let identity = tab.id.uuidString
        let window = try #require(owner.window)
        // Admission can precede the first display refresh. Finish layout as the first key would.
        window.contentView?.layoutSubtreeIfNeeded()
        let editor = try #require(owner.editorStore.existingSystem(for: identity))
        try #require(editor.textView.window === window && editor.canApplyCommandEdit)
        try #require(editor.text.isExactlyEqual(to: original))
        let external = owner.externalFileController
        #expect(external.boundEditor === editor)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
            .appendingPathComponent("New.md")
        await owner.model.saveAs(to: file, expecting: tab.document)
        let saved = try #require(owner.model.activeDocument)
        try #require(saved.state == .clean && saved.text.isExactlyEqual(to: original))
        try #require(try Data(contentsOf: file) == Data(original.utf8))
        external.synchronize(with: saved)
        #expect(external.boundEditor === editor)
        try #require(window.makeFirstResponder(editor.textView))
        editor.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0),
                                      replacementRange: NSRange(location: 0, length: 0))
        defer { editor.textView.unmarkText() }
        try #require(editor.textView.hasMarkedText())
        #expect(external.isComposing)
        let onDisk = Data("External\r\n".utf8)
        try onDisk.write(to: file, options: .atomic)
        let snapshot = try saved.fileStore.readSnapshot(from: file)
        external.handle(.available(snapshot))
        try await ExternalSourceFidelityTests().waitUntil("decision about the disk edit") {
            external.compositionRefresh != nil || owner.model.activeDocument?.text == snapshot.text
        }
        #expect(owner.model.activeDocument?.text.isExactlyEqual(to: original) == true)
        #expect(editor.textView.hasMarkedText())
        #expect(try Data(contentsOf: file) == onDisk)
        #expect(first.activeDocument?.text == "Host")
        try #require(external.isComposing)
        #expect(!owner.windowShouldClose(window))
        #expect(coordinator.controllers.contains { $0 === owner })
    }
}

extension DocumentWindowSettingsTests {
    @Test func staleSaveAsAdmissionCannotBindTheTabThatActivatedInTheMeantime() async throws {
        let domain = "save-admission-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let model = coordinator.makeWindowModel()
        let original = FileDocument(text: "A", recoveryBuffer: coordinator.recoveryBuffer)
        model.tabStore.newTab(document: original)
        let owner = coordinator.makeWindowController(model: model)
        coordinator.addController(owner, addingAsTab: false)
        let watcher = owner.externalFileController
        await watcher.bindTask?.value
        let generation = watcher.lifecycleGeneration
        let pending = try #require(model.reserveSaveAs(for: original))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(domain).appendingPathComponent("B.md")
        try Data("B".utf8).write(to: url)
        let next = try FileDocument(fileURL: url, recoveryBuffer: coordinator.recoveryBuffer).load()
        model.tabStore.newTab(document: next)
        try #require(!model.isAdmittedSaveAsCurrent(pending, for: original))
        await owner.saveDocumentAsFromExplicitOrigin(expecting: original, admission: pending)
        #expect(watcher.lifecycleGeneration == generation)
        #expect(watcher.boundURL == nil)
        #expect(model.activeDocument?.id == next.id)
        #expect(try Data(contentsOf: url) == Data("B".utf8))
    }

    @Test func firstAdmissionPinsTheWatcherBeforeAnotherTabCanActivate() throws {
        let domain = "two-tabs-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let model = coordinator.makeWindowModel()
        let owner = coordinator.makeWindowController(model: model)
        coordinator.addController(owner, addingAsTab: false)
        try #require(model.tabStore.activeTab == nil)
        let first = UUID()
        let next = UUID()
        model.tabStore.newTab(id: first)
        model.tabStore.newTab(id: next)
        let expected = owner.editorStore.system(for: first.uuidString, initialText: "", configuration: .default)
        _ = owner.editorStore.system(for: next.uuidString, initialText: "", configuration: .default)
        #expect(model.tabStore.activeTabID == next)
        #expect(owner.externalFileController.boundEditor === expected)
    }

    @Test(arguments: [true, false])
    func recoverySaveAsFollowsTheDestinationWithoutAnExplicitRebind(_ initiallyUntitled: Bool) async throws {
        let domain = "notice-save-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let model = coordinator.makeWindowModel()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
        let source = directory.appendingPathComponent("Old.md")
        let destination = directory.appendingPathComponent("New.md")
        let original = "Original\r\n"
        try Data(original.utf8).write(to: source)
        let recovery = coordinator.recoveryBuffer
        let document = initiallyUntitled
            ? FileDocument(text: original, recoveryBuffer: recovery)
            : try FileDocument(fileURL: source, recoveryBuffer: recovery).load()
        model.tabStore.newTab(document: document)
        let owner = coordinator.makeWindowController(model: model)
        coordinator.addController(owner, addingAsTab: false)
        let external = owner.externalFileController
        await external.bindTask?.value
        try #require(external.boundURL == document.fileURL?.standardizedFileURL)
        // The recovery notice and its continuation publish via the model directly.
        await model.saveAs(to: destination, expecting: document)
        try #require(model.activeDocument?.fileURL?.standardizedFileURL == destination.standardizedFileURL)
        try #require(try Data(contentsOf: destination) == Data(original.utf8))
        let helper = ExternalSourceFidelityTests()
        try await helper.waitUntil("watcher to follow the published destination") {
            external.boundURL == destination.standardizedFileURL
        }
        await external.bindTask?.value
        let fresh = "On disk\r\n"
        try Data(fresh.utf8).write(to: destination, options: .atomic)
        try await helper.waitUntil("atomic destination reload") {
            model.activeDocument?.text.isExactlyEqual(to: fresh) == true
                && external.boundEditor?.text.isExactlyEqual(to: fresh) == true
        }
        #expect(try Data(contentsOf: source) == Data(original.utf8))
        #expect(model.activeDocument?.state == .clean)
    }
}
