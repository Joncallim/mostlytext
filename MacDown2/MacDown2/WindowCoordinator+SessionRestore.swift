import AppKit
import EditorCore
import FileCore
import Foundation
import Preview
import Workspace

/// The per-tab half of launch-time session restore. Split out of
/// `WindowCoordinator.swift` to stay under the type-body-length lint budget
/// — `restoreSession()` itself (the entry point) stays in the main file.
/// The session file as it was when the app launched, frozen so a restore that
/// starts after the first window has triggered an autosave still sees it.
struct LaunchSessionStore: WorkspaceSessionStoring {
    let session: WorkspaceSession

    func loadSession() -> WorkspaceSession? {
        session
    }

    func saveSession(_: WorkspaceSession) {}
}

extension WindowCoordinator {
    /// Launches that do not restore the previous session (a document opened from
    /// Finder or the command line, "Start with a new document") must still not
    /// lose what that session held UNSAVED: Quit never prompts — it relies on the
    /// session plus recovery — and the first window's autosave would otherwise
    /// overwrite the session file, orphaning the recovery records (#183 review
    /// pass 1). Only the dirty tabs come back; clean ones are not restored.
    func restoreUnsavedSessionTabs() async {
        // One restore, shared: a second caller used to find the session already consumed, return at once, and go
        // on to open its file while the first restore was still creating windows — a duplicate of the same document.
        if let running = unsavedRestoreTask {
            await running.value
            return
        }
        guard let session = consumeLaunchSession() else { return }
        let duringWelcome = firstRunWindow != nil && appSettings.general.launchBehavior == .restorePreviousSession
        launchPublicationBlocked = true
        let task = Task { @MainActor [self] in
            let tempStore = TabStore(
                sessionStore: LaunchSessionStore(session: session),
                recoveryBuffer: recoveryBuffer
            )
            guard await admitLaunchTabs(in: tempStore, frozen: session) else {
                unsavedRestoreTask = nil
                return
            }
            let unsaved = Self.unsavedTabs(in: tempStore.tabs)
            if duringWelcome {
                let clean = tempStore.tabs.filter { $0.document.state == .clean && $0.document.fileURL != nil }
                deferredWelcomeFiles = DeferredWelcomeFiles(clean: clean, session: session)
            }
            guard !unsaved.isEmpty else { return }
            _ = restore(tabs: unsaved)
            updateKeyModel()
        }
        unsavedRestoreTask = task
        await task.value
    }

    /// Restores the saved session, creating one window per document and
    /// grouping them as tabs in a single native tab group. Falls back to an
    /// untitled window when there is nothing to restore.
    ///
    /// Reads the session frozen at launch, not the live file: a Quit during the grace period publishes a session
    /// built from the (still empty) window list, and re-reading the file here would restore that emptied session.
    func restoreSession(createsUntitledWhenEmpty: Bool = true) async {
        // A command arriving while Welcome was visible may have already
        // consumed the draft records. The live session file may now describe
        // open windows and is never a second source of launch records.
        await unsavedRestoreTask?.value
        if let deferred = deferredWelcomeFiles {
            await finishWelcomeRestore(deferred.tabs, activeID: deferred.activeID)
            deferredWelcomeFiles = nil
            if createsUntitledWhenEmpty, controllers.isEmpty {
                newDocument()
            }
            return
        }
        let frozen = consumeLaunchSession() ?? .empty
        let tempStore = TabStore(sessionStore: LaunchSessionStore(session: frozen), recoveryBuffer: recoveryBuffer)
        guard await admitLaunchTabs(in: tempStore, frozen: frozen) else { return }

        guard !tempStore.tabs.isEmpty else {
            if createsUntitledWhenEmpty, controllers.isEmpty {
                newDocument()
            }
            return
        }

        let (firstController, _) = restore(tabs: tempStore.tabs)
        activate(controller: firstController, activeID: tempStore.activeTabID)
        updateKeyModel()
    }

    /// The command listener may already be opening one of these files.
    /// Use the same per-file queue and the clean tabs already admitted at
    /// launch. Only backing files need refreshing after time in Welcome.
    private func finishWelcomeRestore(_ tabs: [WorkspaceTab], activeID: UUID?) async {
        // A user can close any previously restored tab between reads.
        // Resolve only live participants when attaching or activating.
        var restoredIDs: Set<UUID> = []
        func belongsToRestore(_ controller: WindowController) -> Bool {
            guard !controller.isClosed, controller.window != nil,
                  let id = controller.model.tabStore.activeTabID else { return false }
            return restoredIDs.contains(id)
        }
        for tab in tabs {
            guard let file = tab.document.fileURL else { continue }
            let key = Self.openSerializationKey(for: file.resolvingFinalSymlink())
            await documentOpens.run(key: key) { [self] in
                guard deferredWelcomeFiles?.contains(tab.id) == true,
                      controllerForDocument(url: file) == nil else { return }
                let read = Task.detached(priority: .utility) { try tab.document.load() }
                guard let loaded = try? await read.value, deferredWelcomeFiles?.contains(tab.id) == true,
                      controllerForDocument(url: file) == nil else { return }
                deferredWelcomeFiles?.consume(id: tab.id)
                var refreshed = tab
                refreshed.document = loaded
                let controller = makeRestoredController(tab: refreshed)
                controllers.append(controller)
                scheduleSaveSession()
                applyRestoredState(controller: controller, tab: refreshed)
                if let front = newerKeyWindow(than: 0), let window = controller.window {
                    front.addTabbedWindow(window, ordered: .below)
                } else {
                    if let previous = controllers.last(where: { belongsToRestore($0) })?.window,
                       let window = controller.window {
                        Self.attach(window, after: previous)
                    }
                    controller.showWindow(nil)
                }
                restoredIDs.insert(tab.id)
            }
        }
        let first = controllers.first { belongsToRestore($0) }
        activate(controller: first, activeID: activeID)
        updateKeyModel()
    }

    /// Ordinary launches arrive with all recovery reads complete. Direct
    /// restores (including isolated tests) must also keep the frozen session
    /// through a failed read and refuse publication until it can be retried.
    private func admitLaunchTabs(in store: TabStore, frozen: WorkspaceSession?) async -> Bool {
        launchPublicationBlocked = true
        defer { admittingLaunchFiles = [] }
        await store.restoreSessionIfNeeded(using: launchRecovery)
        guard !store.recoveryPublicationBlocked else {
            launchSession = frozen
            return false
        }
        launchRecovery = nil
        launchPublicationBlocked = false
        return true
    }

    /// Waits for whatever launch restore is already running (never starts one). Quit must not publish a session
    /// while windows are still being created from the previous one — it is built from `controllers`, so it would be
    /// empty and would overwrite the file, orphaning every dirty tab's recovery.
    func awaitLaunchRestore() async {
        await restoreTask?.value
        await unsavedRestoreTask?.value
    }

    /// A termination snapshot owns the publication lane. Any autosave already
    /// in flight is cancelled and drained before restoration and publication.
    func cancelAndDrainScheduledSessionSaveForTermination() async {
        let pendingSave = saveTask
        saveTask = nil
        pendingSave?.cancel()
        await pendingSave?.value
    }

    /// Drains fixture startup autosaves before a controlled publication interleaving.
    func awaitScheduledSessionSaveForTesting() async {
        await saveTask?.value
    }

    /// The Quit-time session save: after any in-flight restore has produced its windows.
    func saveSessionForTermination() async -> SessionSaveResult {
        let wasTerminationSaveInProgress = terminationSaveInProgress
        terminationSaveInProgress = true
        defer { terminationSaveInProgress = wasTerminationSaveInProgress }
        await cancelAndDrainScheduledSessionSaveForTermination()
        await awaitLaunchRestore()
        return await saveSessionResult()
    }

    /// What a Finder/Dock open must wait for before it opens its files: any launch restore still in flight (the
    /// grace-period task, a normal full restore, or the unsaved-tabs restore), so the restored windows exist and
    /// the open finds them instead of creating a second window for the same file.
    func settleLaunchRestoration() async {
        await restoreTask?.value
        await restoreUnsavedSessionTabs()
    }

    /// The launch-time session, once. A normal restore consumes it too: the tabs it restores are
    /// then live, and a later `restoreUnsavedSessionTabs()` (the first Finder open after launch)
    /// would otherwise bring every still-unsaved one back a SECOND time — two editors sharing one
    /// document and recovery key.
    func consumeLaunchSession() -> WorkspaceSession? {
        admittingLaunchFiles = launchSession?.tabs.compactMap(\.fileURL) ?? []
        defer { launchSession = nil }
        return launchSession
    }

    static func unsavedTabs(in tabs: [WorkspaceTab]) -> [WorkspaceTab] {
        tabs.filter { $0.document.state == .dirty || $0.document.state == .conflict }
    }

    func restore(tabs: [WorkspaceTab]) -> (WindowController?, NSWindow?) {
        var firstController: WindowController?
        var firstWindow: NSWindow?
        var previousWindow: NSWindow?

        // The frozen launch session predates every New Document request.
        // Insert in order immediately before the newer key tab. Showing
        // these windows one by one would transfer typing to a restored draft.
        let front = newerKeyWindow(than: 0)
        for tab in tabs {
            let controller = makeRestoredController(tab: tab)
            controllers.append(controller)
            scheduleSaveSession()
            applyRestoredState(controller: controller, tab: tab)

            if firstController == nil {
                firstController = controller
                firstWindow = controller.window
            }
            if let front, let window = controller.window {
                front.addTabbedWindow(window, ordered: .below)
            } else if previousWindow == nil {
                controller.showWindow(nil)
            } else if let previousWindow, let newWindow = controller.window {
                // After the PREVIOUS tab, not the first: AppKit inserts a tab right after
                // the receiver, so chaining everything off the first window reversed the
                // restored order (A B C D came back A D C B).
                Self.attach(newWindow, after: previousWindow)
                controller.showWindow(nil)
            }
            previousWindow = controller.window
        }

        return (firstController, firstWindow)
    }

    static func attach(_ window: NSWindow, after previous: NSWindow) {
        previous.addTabbedWindow(window, ordered: .above)
    }

    /// `items` (windows' owners, in creation order) arranged in the order their tabs
    /// appear in the tab strip. Creation order is not strip order — a new tab is appended
    /// even when inserted next to the key tab, and tabs can be dragged — so saving it
    /// directly restored tabs in a different order than the user arranged them. Separate
    /// tab groups stay in first-seen order; items without a window keep their place.
    static func inTabOrder<Item>(_ items: [Item], window: (Item) -> NSWindow?) -> [Item] {
        var result: [Item] = []
        var seenGroups: [NSWindowTabGroup] = []
        for item in items {
            guard let group = window(item)?.tabGroup else {
                result.append(item)
                continue
            }
            if seenGroups.contains(where: { $0 === group }) {
                continue
            }
            seenGroups.append(group)
            for tabWindow in group.windows {
                if let member = items.first(where: { window($0) === tabWindow }) {
                    result.append(member)
                }
            }
        }
        return result
    }

    /// The item whose tab was active when the session is written. While the app is inactive (a `git pull` reloading
    /// a file, a Dock Quit, a logout) no window is key, which used to record no active tab and restore the first one.
    /// Falls back to the main window, then to the visible tab of a tab group.
    static func activeSessionItem<Item>(
        _ items: [Item],
        window: (Item) -> NSWindow?,
        mainWindow: NSWindow?
    ) -> Item? {
        if let key = items.first(where: { window($0)?.isKeyWindow == true }) {
            return key
        }
        if let mainWindow, let main = items.first(where: { window($0) === mainWindow }) {
            return main
        }
        return items.first { item in
            guard let itemWindow = window(item), let group = itemWindow.tabGroup else { return false }
            return group.selectedWindow === itemWindow
        }
    }

    func makeRestoredController(tab: WorkspaceTab) -> WindowController {
        let model = makeWindowModel()
        model.tabStore.newTab(id: tab.id, document: tab.document)
        // Hosting can mount a default split synchronously. Switching to
        // Preview Only afterwards detaches that editor and loses the
        // restored offset before the user first shows it.
        if let previewLayout = tab.previewLayout {
            model.tabStore.setPreviewLayout(previewLayout, for: tab.id)
        }
        return makeWindowController(model: model)
    }

    private func applyReadingPosition(
        _ tab: WorkspaceTab, to textSystem: EditorTextSystem, in controller: WindowController
    ) {
        if let cursorPosition = tab.cursorPosition {
            let length = tab.selectionLength ?? 0
            textSystem.selectedRange = NSRange(location: cursorPosition, length: length)
        }
        if let scrollOffset = tab.scrollOffset {
            if scrollOffset > 0, PreviewRouter.previewKind(for: tab.document.format) == .markdown {
                controller.markdownPreviewNavigation.restoringTabID = tab.id
            }
            textSystem.scrollOffset = CGFloat(scrollOffset)
        }
        if isReadingMarkdownPreview(tab), let offset = tab.previewSourceOffset {
            textSystem.restoreHiddenPreviewSourceOffset(offset)
            if textSystem.hiddenPreviewSourceOffset != nil {
                controller.markdownPreviewNavigation.restoringTabID = tab.id
            }
        }
    }

    func applyRestoredState(controller: WindowController, tab: WorkspaceTab) {
        let identity = tab.id.uuidString
        guard let textSystem = controller.editorStore.existingSystem(for: identity) else { return }
        applyReadingPosition(tab, to: textSystem, in: controller)
        if let previewMode = tab.previewMode {
            controller.model.tabStore.setPreviewMode(previewMode, for: tab.id)
        }
        if tab.syntaxFormat.id != tab.document.format.id {
            controller.model.tabStore.setSyntaxMode(tab.syntaxFormat.id, for: tab.id)
        }
        if let bookmark = tab.folderRootBookmark {
            var stale = false
            if let root = try? URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                let lexical = tab.folderRootAlias.flatMap {
                    PhysicalFileIdentity.matches($0, root) ? $0 : nil
                } ?? root
                controller.model.setFolderRoot(lexical)
                controller.enqueueFileTreeRoot(lexical, accessURL: root)
                if stale {
                    // The next debounced session save rewrites the optional
                    // bookmark without changing the session schema.
                    scheduleSaveSession()
                }
            } else {
                // Access can be temporarily unavailable to this process.
                // Preserve the original bytes for a later launch without
                // opening, indexing or minting access from the alias.
                controller.unresolvedSessionFolder = .init(tabID: tab.id, data: bookmark, alias: tab.folderRootAlias)
            }
        }
    }

    func activate(controller: WindowController?, activeID: UUID?) {
        // A deferred Welcome restore may have no clean files left to
        // present and still remember the previous active dirty tab.
        guard newerKeyWindow(than: 0) == nil else { return }
        let activeController: WindowController? = {
            guard let activeID else { return nil }
            return controllers.first { $0.model.tabStore.activeTabID == activeID }
        }()
        guard let windowToActivate = (activeController ?? controller)?.window else { return }
        // Set the tab group's selection explicitly. Under native tabbing,
        // makeKeyAndOrderFront alone is not enough: the last-shown window
        // remains the tab group's selectedWindow and re-emerges as key on the
        // next run loop, overwriting the restored active tab.
        windowToActivate.tabGroup?.selectedWindow = windowToActivate
        windowToActivate.makeKeyAndOrderFront(nil)
    }
}

/// A command can admit the dirty tabs before Welcome is dismissed.
/// Keep the other session records in autosaves until their own editors
/// take over. An explicitly opened and closed file must not come back.
struct DeferredWelcomeFiles {
    private(set) var tabs: [WorkspaceTab]
    private(set) var records: [TabRecord]
    let activeID: UUID?

    init(clean: [WorkspaceTab], session: WorkspaceSession) {
        tabs = clean
        activeID = session.activeTabID
        let ids = Set(clean.map(\.id))
        records = session.tabs.filter { ids.contains($0.id) }
    }

    func contains(_ id: UUID) -> Bool {
        records.contains { $0.id == id }
    }

    mutating func consume(id: UUID) {
        tabs.removeAll { $0.id == id }
        records.removeAll { $0.id == id }
    }

    mutating func consume(_ file: URL) {
        let ids = Set(tabs.compactMap { tab -> UUID? in
            guard let url = tab.document.fileURL, PhysicalFileIdentity.matches(url, file) else { return nil }
            return tab.id
        })
        tabs.removeAll { ids.contains($0.id) }
        records.removeAll { ids.contains($0.id) }
    }
}
