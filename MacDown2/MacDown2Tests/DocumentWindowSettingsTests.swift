import AppKit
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
struct DocumentWindowSettingsTests {
    private func isolatedCoordinator(domain: String) throws -> WindowCoordinator {
        let defaults = try #require(UserDefaults(suiteName: domain))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let settings = AppSettingsModel(store: UserDefaultsAppSettingsStore(defaults: defaults))
        let preferences = FileTreePreferences(store: UserDefaultsFileTreePreferenceStore(defaults: defaults))
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        return WindowCoordinator(
            sessionStore: NoOpSessionStore(), recoveryBuffer: recovery,
            themeController: ThemeController(), grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: settings, workspaceStateStore: WorkspaceStateStore(defaults: defaults)
        )
    }

    private func cleanUp(domain: String) {
        UserDefaults(suiteName: domain)?.removePersistentDomain(forName: domain)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain, isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func distinctDocumentRootsReceiveInitialAndLiveSharedSettings() async throws {
        let domain = "document-window-settings-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(domain, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        var store = UserDefaultsAppSettingsStore(defaults: defaults)
        store.editor = EditorSettings(font: FontDescriptor(familyName: "Missing Fixture Font", size: 23),
                                      indentationWidth: 2)
        let settings = AppSettingsModel(store: store)
        let preferences = FileTreePreferences(store: UserDefaultsFileTreePreferenceStore(defaults: defaults))
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let coordinator = WindowCoordinator(
            sessionStore: NoOpSessionStore(), recoveryBuffer: recovery,
            themeController: ThemeController(), grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: settings, workspaceStateStore: WorkspaceStateStore(defaults: defaults)
        )
        defer {
            for controller in coordinator.controllers {
                coordinator.removeController(controller)
                controller.close()
            }
        }

        let first = try makeWindow(coordinator: coordinator, recovery: recovery)
        let second = try makeWindow(coordinator: coordinator, recovery: recovery)
        try #require(first !== second)
        try await requireSettings(in: [first, second], fontSize: 23, indentation: 2)

        settings.editor.font.size = 31
        settings.editor.indentationWidth = 8
        try await requireSettings(in: [first, second], fontSize: 31, indentation: 8)
        let later = try makeWindow(coordinator: coordinator, recovery: recovery)
        try await requireSettings(in: [first, second, later], fontSize: 31, indentation: 8)
        #expect(store.editor.font.size == 31)
        #expect(store.editor.indentationWidth == 8)
    }

    private func makeWindow(coordinator: WindowCoordinator, recovery: RecoveryBuffer) throws -> WindowController {
        let model = coordinator.makeWindowModel()
        model.tabStore.newTab(document: FileDocument(text: "Settings fixture\n", recoveryBuffer: recovery))
        let tabID = try #require(model.tabStore.activeTab?.id)
        model.tabStore.setPreviewLayout(.editorOnly, for: tabID)
        let controller = WindowController(
            model: model, coordinator: coordinator, themeController: coordinator.themeController,
            grammarRegistry: coordinator.grammarRegistry, fileTreePreferences: coordinator.fileTreePreferences
        )
        coordinator.controllers.append(controller)
        return controller
    }

    private func requireSettings(in controllers: [WindowController], fontSize: CGFloat,
                                 indentation: Int) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while true {
            var matches = true
            for controller in controllers {
                let window = try #require(controller.window)
                window.contentView?.layoutSubtreeIfNeeded()
                let tab = try #require(controller.model.tabStore.activeTab)
                let system = try #require(controller.editorStore.existingSystem(for: tab.id.uuidString))
                matches = matches && !system.isDetachedFromEditorView && system.textView.font?.pointSize == fontSize
                    && system.editingAssistConfiguration.indentationWidth == indentation
            }
            if matches {
                return
            }
            try #require(ContinuousClock.now < deadline,
                         "Every actual document root must receive initial and changed shared settings")
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

extension DocumentWindowSettingsTests {
    @Test func fontMenuIncludesSystemAndCurrentChoiceOnAMacWithoutTheRequestedFamily() {
        let system = FontDescriptor.systemMonospacedDefault.familyName
        let installed = ["Menlo", "Andale Mono"]
        let missing = "Unavailable fixture"
        let choices = EditorSettingsPane.fontChoices(installed: installed, selected: missing)
        #expect(choices.contains(missing))
        #expect(choices.contains(system))
        let choicesWithSystem = EditorSettingsPane.fontChoices(installed: installed + [system], selected: system)
        #expect(choicesWithSystem.filter { $0 == system }.count == 1)
        #expect(choicesWithSystem.contains("Menlo"))
    }

    @Test func initialStatusReflectsAnExistingPrimarySelectionBeforeTheNextKeystroke() throws {
        let domain = "editor-focus-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let text = "One\r\nTwo 😀\r\nThree\n"
        let model = coordinator.makeWindowModel()
        model.tabStore.newTab(document: FileDocument(text: text, recoveryBuffer: coordinator.recoveryBuffer))
        let controller = coordinator.makeWindowController(model: model)
        coordinator.addController(controller, addingAsTab: false)
        let tab = try #require(model.tabStore.activeTab)
        let system = try #require(controller.editorStore.existingSystem(for: tab.id.uuidString))
        let range = (text as NSString).range(of: "Three")
        system.selectionSet = .init(single: range)
        let split = FolderSearchTestSupport.makeSplit(controller: controller, tab: tab, text: text)
        #expect(split.statusBarSelection == range)
        #expect(system.text == text)
    }

    @Test(arguments: [false, true])
    func newDocumentTakesFirstKeystrokeAfterRecoveryAdmission(addAsTab: Bool) async throws {
        let domain = "editor-focus-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        let ready = FolderSearchGate()
        defer {
            ready.release()
            coordinator.controllers.forEach { $0.close() }
        }
        let first = coordinator.makeWindowModel()
        first.tabStore.newTab(document: FileDocument(text: "Host", recoveryBuffer: coordinator.recoveryBuffer))
        let host = coordinator.makeWindowController(model: first)
        coordinator.addController(host, addingAsTab: false)
        let hostWindow = try #require(host.window)
        hostWindow.makeKeyAndOrderFront(nil)
        hostWindow.makeKey()
        coordinator.onNewDocumentLifetimePrepared = { await ready.wait() }
        coordinator.newDocument(addAsTab: addAsTab, relativeTo: hostWindow)
        let owner = try #require(coordinator.controllers.first { $0 !== host })
        let window = try #require(owner.window)
        // No intervening yield. Creation has to begin before AppKit
        // can dispatch the first key to a newly presented window.
        #expect(owner.model.isCreatingDocument)
        let admitted = await FolderSearchGate.waitForEntry(ready.entered)
        try #require(admitted)
        try #require(owner.model.activeDocument == nil)
        window.makeKey()
        try #require(window.isKeyWindow)
        ready.release()
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        let tab = try #require(owner.model.tabStore.activeTab)
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while ContinuousClock.now < deadline {
            if let live = owner.editorStore.existingSystem(for: tab.id.uuidString),
               window.firstResponder === live.textView {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let editor = try #require(owner.editorStore.existingSystem(for: tab.id.uuidString))
        try #require(editor.textView.window === window && editor.canApplyCommandEdit)
        #expect(window.firstResponder === editor.textView)
        #expect(first.activeDocument?.text == "Host")
    }
}

extension DocumentWindowSettingsTests {
    @Test(arguments: ["window", "input", "preview", "close"])
    func pendingNewDocumentCannotStealFocusAfterAnotherChoice(_ choice: String) async throws {
        let domain = "editor-focus-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        let ready = FolderSearchGate()
        defer {
            ready.release()
            coordinator.controllers.forEach { $0.close() }
        }
        if choice == "preview" {
            coordinator.appSettings.previewExport.defaultPreviewLayout = .previewOnly
        }
        coordinator.onNewDocumentLifetimePrepared = { await ready.wait() }
        coordinator.newDocument()
        let owner = try #require(coordinator.controllers.last)
        let window = try #require(owner.window as? DocumentWindow)
        let admitted = await FolderSearchGate.waitForEntry(ready.entered)
        try #require(admitted)
        try #require(window.newDocumentFocus != nil && owner.model.activeDocument == nil)
        let task = try #require(coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)])

        switch choice {
        case "window":
            let other = NSWindow(contentRect: NSRect(x: 60, y: 80, width: 350, height: 200),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            other.isReleasedWhenClosed = false
            other.makeKeyAndOrderFront(nil)
            other.makeKey()
            try #require(other.isKeyWindow)
            other.close()
            window.makeKeyAndOrderFront(nil)
        case "input":
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\t",
                charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48
            ))
            window.sendEvent(event)
        case "close": owner.close()
        default: break
        }
        ready.release()
        await task.value
        #expect(window.newDocumentFocus == nil)
        if choice == "close" {
            #expect(owner.isClosed)
            #expect(owner.model.activeDocument == nil)
        } else {
            #expect(owner.model.activeDocument?.text == "")
        }
    }
}

extension DocumentWindowSettingsTests {
    @Test func typingWhilePreparingDoesNotDisableTheNewEditor() async throws {
        let domain = "editor-focus-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        let ready = FolderSearchGate()
        defer {
            ready.release()
            coordinator.controllers.forEach { $0.close() }
        }
        coordinator.onNewDocumentLifetimePrepared = { await ready.wait() }
        coordinator.newDocument()
        let owner = try #require(coordinator.controllers.last)
        let window = try #require(owner.window as? DocumentWindow)
        let admitted = await FolderSearchGate.waitForEntry(ready.entered)
        try #require(admitted && window.isKeyWindow && window.newDocumentFocus != nil)
        try #require(owner.model.activeDocument == nil)
        func press(_ key: String, code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: code
            ))
            window.sendEvent(event)
        }
        try press("a", code: 0)
        #expect(window.newDocumentFocus != nil)
        ready.release()
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        let tab = try #require(owner.model.tabStore.activeTab)
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while ContinuousClock.now < deadline {
            if let live = owner.editorStore.existingSystem(for: tab.id.uuidString),
               window.firstResponder === live.textView {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        let editor = try #require(owner.editorStore.existingSystem(for: tab.id.uuidString))
        try #require(window.firstResponder === editor.textView)
        // No event is recorded and replayed by a subsequent document.
        #expect(editor.text == "")
        try press("b", code: 11)
        #expect(editor.text == "b")
    }

    @Test(arguments: [true, false])
    func aQueuedKeyboardHandoffRespectsPreviewOnly(viaCommand: Bool) async throws {
        let domain = "editor-focus-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let model = coordinator.makeWindowModel()
        model.tabStore.newTab(document: FileDocument(text: "Original", recoveryBuffer: coordinator.recoveryBuffer))
        let owner = coordinator.makeWindowController(model: model)
        coordinator.addController(owner, addingAsTab: false)
        let window = try #require(owner.window as? DocumentWindow)
        let tab = try #require(model.tabStore.activeTab)
        let editor = try #require(owner.editorStore.existingSystem(for: tab.id.uuidString))
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        while editor.textView.window == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(editor.textView.window === window && window.isKeyWindow)
        try #require(window.makeFirstResponder(nil))
        let request = NewDocumentFocus()
        request.document = DocumentActionAuthority(model: model)
        window.newDocumentFocus = request
        window.finishNewDocumentFocus(editor: editor)
        try #require(request.scheduled)
        if viaCommand {
            coordinator.updateKeyModel()
            try #require(coordinator.keyModel === model)
            coordinator.setPreviewLayout(.previewOnly)
            #expect(window.newDocumentFocus == nil)
            coordinator.setPreviewLayout(.editorOnly)
        } else {
            model.tabStore.setPreviewLayout(.previewOnly, for: tab.id)
        }
        await Task.yield()
        while window.newDocumentFocus != nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(window.newDocumentFocus == nil)
        #expect(window.firstResponder !== editor.textView)
        #expect(model.activeDocument?.text == "Original")
    }
}

extension DocumentWindowSettingsTests {
    @Test(arguments: [false, true])
    func firstEventAfterAdmissionDoesNotWaitForAnotherLayout(addAsTab: Bool) async throws {
        let domain = "editor-focus-\(UUID().uuidString)"
        defer { cleanUp(domain: domain) }
        let coordinator = try isolatedCoordinator(domain: domain)
        defer { coordinator.controllers.forEach { $0.close() } }
        let hostModel = coordinator.makeWindowModel()
        hostModel.tabStore.newTab(document: FileDocument(text: "Old", recoveryBuffer: coordinator.recoveryBuffer))
        let host = coordinator.makeWindowController(model: hostModel)
        coordinator.addController(host, addingAsTab: false)
        coordinator.newDocument(addAsTab: addAsTab, relativeTo: host.window)
        let owner = try #require(coordinator.controllers.first { $0 !== host })
        let window = try #require(owner.window)
        await coordinator.pendingNewDocumentTasks[ObjectIdentifier(owner)]?.value
        let tab = try #require(owner.model.tabStore.activeTab)
        try #require(window.isKeyWindow)
        // Dispatch on admission, without a run-loop spin to attach the text view.
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
        ))
        window.sendEvent(event)
        #expect(owner.editorStore.existingSystem(for: tab.id.uuidString)?.text == "a")
        #expect(hostModel.activeDocument?.text == "Old")
    }
}
