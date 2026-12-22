import AppKit
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension DocumentWindowSettingsTests {
    @Test(arguments: [false, true], [false, true])
    func earlierFileOpenPreservesLaterTyping(addAsTab: Bool, existing: Bool) async throws {
        let domain = "application-open-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain, isDirectory: true)
        let url = directory.appendingPathComponent("file.md")
        let original = Data("Original".utf8)
        try original.write(to: url)
        if existing {
            await coordinator.openDocument(at: url)
        } else {
            coordinator.newDocument()
        }
        let host = try #require(coordinator.controllers.first)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(host)]?.value
        let held = FolderSearchGate()
        defer { held.release() }
        coordinator.restoreTask = Task { await held.wait() }
        let opening = coordinator.openApplicationDocuments([url, url])
        try #require(await FolderSearchGate.waitForEntry(held.entered))
        coordinator.newDocument(addAsTab: addAsTab, relativeTo: host.window)
        let owner = try #require(coordinator.controllers.first { $0 !== host })
        let window = try #require(owner.window)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        let tab = try #require(owner.model.tabStore.activeTab)
        try #require(window.isKeyWindow)
        held.release()
        await opening.value
        let target = try #require(coordinator.controllerForDocument(url: url))
        #expect(coordinator.controllers.count == (existing ? 2 : 3))
        let key = try #require(NSApp.keyWindow)
        #expect(key === window)
        if !existing {
            let group = try #require(window.tabGroup)
            #expect(group.windows.contains { $0 === target.window })
            #expect(group.selectedWindow === window)
        }
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: key.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
        ))
        key.sendEvent(event)
        #expect(owner.editorStore.existingSystem(for: tab.id.uuidString)?.text == "a")
        #expect(target.model.activeDocument?.text == "Original")
        #expect(try Data(contentsOf: url) == original)
        await coordinator.openApplicationDocuments([url]).value
        #expect(target.window?.isKeyWindow == true)
        #expect(coordinator.controllers.count == (existing ? 2 : 3))
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func earlierDraftRestoreDoesNotRetargetANewerNewDocument(unsavedOnly: Bool) async throws {
        let (coordinator, root) = try await makeCoordinatorWithADirtySession()
        defer {
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }
        let url = root.appendingPathComponent("doc.md")
        let held = FolderSearchGate()
        defer { held.release() }
        coordinator.restoreTask = Task {
            await held.wait()
            if unsavedOnly {
                await coordinator.restoreUnsavedSessionTabs()
            } else {
                await coordinator.restoreSession()
            }
        }
        let request = coordinator.openApplicationDocuments([url], folder: root)
        try #require(await FolderSearchGate.waitForEntry(held.entered))
        coordinator.newDocument()
        let owner = try #require(coordinator.controllers.first)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        try #require(owner.window?.isKeyWindow == true)
        held.release()
        await request.value
        let target = try #require(coordinator.controllerForDocument(url: url))
        #expect(coordinator.controllers.count == 2)
        #expect(owner.window?.isKeyWindow == true)
        let group = try #require(owner.window?.tabGroup)
        #expect(group.windows.contains { $0 === target.window })
        #expect(group.selectedWindow === owner.window)
        #expect(owner.model.folderURL == nil)
        #expect(target.model.folderURL == root.standardizedFileURL)
        #expect(target.model.activeDocument?.text == "unsaved")
        #expect(try Data(contentsOf: url) == Data("on disk".utf8))
    }
}

extension LaunchRestoreSettlingTests {
    @Test(arguments: [false, true])
    func lateWelcomeFilesPreserveStartWriting(twoClean: Bool) async throws {
        try await whileWelcomeIsVisible(twoClean: twoClean) { coordinator, clean, _ in
            await coordinator.settleLaunchRestoration()
            let draft = try #require(coordinator.controllers.first)
            coordinator.newDocument()
            let owner = try #require(coordinator.controllers.first { $0 !== draft })
            await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
            try #require(owner.window?.isKeyWindow == true)
            coordinator.firstRunWindow?.close()
            coordinator.firstRunWindow = nil
            coordinator.scheduleSessionRestore(createsUntitledWhenEmpty: false) { false }
            await coordinator.awaitLaunchRestore()
            let key = try #require(NSApp.keyWindow)
            #expect(key === owner.window)
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: key.windowNumber, context: nil, characters: "a",
                charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
            ))
            key.sendEvent(event)
            #expect(owner.model.activeDocument?.text == "a")
            #expect(draft.model.activeDocument?.text == "unsaved")
            #expect(coordinator.controllerForDocument(url: clean)?.model.activeDocument?.text == "other")
            #expect(coordinator.controllers.count == (twoClean ? 4 : 3))
            #expect(try Data(contentsOf: clean) == Data("other".utf8))
        }
    }
}

extension DocumentWindowSettingsTests {
    @Test func closingTheNewDocumentReleasesTheOlderOpen() async throws {
        let domain = "application-open-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
            .appendingPathComponent("file.md")
        try Data("safe".utf8).write(to: url)
        coordinator.newDocument()
        let host = try #require(coordinator.controllers.first)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(host)]?.value
        let held = FolderSearchGate()
        defer { held.release() }
        coordinator.restoreTask = Task { await held.wait() }
        let request = coordinator.openApplicationDocuments([url])
        try #require(await FolderSearchGate.waitForEntry(held.entered))
        coordinator.newDocument()
        let newer = try #require(coordinator.controllers.first { $0 !== host })
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(newer)]?.value
        newer.close()
        host.window?.makeKeyAndOrderFront(nil)
        try #require(newer.isClosed && host.window?.isKeyWindow == true)
        held.release()
        await request.value
        let target = try #require(coordinator.controllerForDocument(url: url))
        #expect(target.window?.isKeyWindow == true)
        #expect(target.model.activeDocument?.text == "safe")
    }
}
