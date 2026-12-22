import AppKit
import AppSettings
import Combine
import CommandBridge
import EditorCore
import ExportService
import FileCore
import FileTree
import Foundation
import Highlighting
import TextFilters
import Themes
import Workspace

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    private(set) var coordinator: WindowCoordinator!
    private(set) var themeController: ThemeController!
    private(set) var themeCatalog: ThemeCatalogModel!
    private(set) var grammarRegistry: GrammarRegistry!
    private(set) var fileTreePreferences: FileTreePreferences!
    private(set) var recentFolderRoots: RecentFolderRoots!
    private(set) var recentFileDocuments: RecentFileDocuments!
    private(set) var appSettings: AppSettingsModel!
    let updateChannel = UpdateChannelController()
    let textFilterMenu = TextFilterMenuCatalog()
    private var sessionStore: WorkspaceSessionStoring!
    private var recoveryBuffer: RecoveryBuffer!
    private var workspaceStateStore: (any WorkspaceStateStoring)!
    private let launchURLs: [URL]
    private let uiTestSessionDirectory: URL?
    private let launchFolderURL: URL?
    private var hasPendingDocumentOpen = false
    var commandServer: CommandApplicationServer?
    private let defaults: UserDefaults
    private var shouldShowFirstRun: Bool {
        Self.launchArguments.contains("-UITesting") ? Self.launchArguments.contains("-ForceFirstRun")
            : !defaults.bool(forKey: Self.hasCompletedFirstRunKey)
    }

    let startup: ApplicationMigrationStartup
    private let settingsStore: UserDefaultsAppSettingsStore
    @Published private(set) var normalLaunchReady = false
    private var startupOpenURLs: [URL] = []
    private var startupWindow: LegacyImportWindowController?
    private static let hasCompletedFirstRunKey = "com.joncallim.macdown2.hasCompletedFirstRun"

    override init() {
        Self.validateUITestLaunch()
        let args = Self.launchArguments
        let isUITesting = args.contains("-UITesting")

        // EPIC-22/#150: MacDown2Tests (non-UI app-target tests) is
        // intentionally serial-only -- see SingleTestInstanceGuard's own
        // doc comment for the full root-cause writeup. A no-op for a normal
        // launch, for `-UITesting` (its own separate isolation below already
        // applies), and for a genuinely single, correctly-serial test run.
        if !isUITesting {
            SingleTestInstanceGuard.enforceSingleInstance()
        }

        uiTestSessionDirectory = isUITesting ? Self.sessionDirectory(from: args) : nil
        let defaults = uiTestSessionDirectory.map(Self.prepareUITestState) ?? .standard
        let bypassImport = isUITesting || SingleTestInstanceGuard.isRunningUnderXCTest
        let identity = Bundle.main.bundleIdentifier ?? "com.joncallim.MacDown2"
        if bypassImport {
            settingsStore = UserDefaultsAppSettingsStore(defaults: defaults)
        } else {
            // Bind both import and ordinary settings to the exact same saved
            // domain, excluding registered/global fallback values.
            settingsStore = (try? UserDefaultsAppSettingsStore(persistentDomainName: identity))
                ?? UserDefaultsAppSettingsStore(defaults: defaults)
        }
        startup = InstallationMigrationEnvironment.makeStartup(
            store: settingsStore,
            identity: identity,
            disabled: bypassImport
        )

        self.defaults = defaults
        launchURLs = Self.openFilesPaths(from: args).map { URL(fileURLWithPath: $0) }
        launchFolderURL = Self.openFolderPath(from: args).map { URL(fileURLWithPath: $0, isDirectory: true) }
        super.init()
        ComponentTestHostPresentation.installIconIfRequired(
            isTestHost: SingleTestInstanceGuard.isRunningUnderXCTest, isUITesting: isUITesting
        ) { NSApplication.shared.applicationIconImage = $0 }
        if bypassImport {
            constructApplicationModels()
        }
    }

    private func constructApplicationModels() {
        let args = Self.launchArguments
        let launchRecovery = startup.takeLaunchRecovery()
        configureSessionStores(launchRecovery)
        themeController = ThemeController(preferenceStore: UserDefaultsThemePreferenceStore(defaults: defaults))
        themeCatalog = makeThemeCatalog(controller: themeController, args: args)
        grammarRegistry = GrammarRegistry()
        fileTreePreferences = FileTreePreferences(store: UserDefaultsFileTreePreferenceStore(defaults: defaults))
        recentFolderRoots = RecentFolderRoots(
            preferences: fileTreePreferences,
            preservesUnavailableBookmarks: startup.locations != nil
        )
        recentFileDocuments = RecentFileDocuments(
            preferences: fileTreePreferences,
            preservesUnavailableBookmarks: startup.locations != nil
        )
        appSettings = AppSettingsModel(store: settingsStore)
        connectThemeAppearanceOverride()

        coordinator = WindowCoordinator(
            sessionStore: sessionStore,
            panelProvider: NSFilePanelProvider(),
            recoveryBuffer: recoveryBuffer,
            launchRecovery: launchRecovery,
            themeController: themeController,
            grammarRegistry: grammarRegistry,
            fileTreePreferences: fileTreePreferences,
            recentFolderRoots: recentFolderRoots,
            recentFileDocuments: recentFileDocuments,
            appSettings: appSettings,
            workspaceStateStore: workspaceStateStore,
            snippetStore: startup.locations.map { SnippetStore(fileURL: $0.snippets) } ?? SnippetStore(),
            commandsDirectory: uiTestSessionDirectory?.appendingPathComponent("Commands", isDirectory: true)
                ?? startup.locations?.commands ?? TextFilterCommandDiscovery.commandsDirectory,
            exportRecoveryLocation: startup.locations.map { ExportRecoveryLocation(directory: $0.exportRecovery) }
        )
    }

    func applicationDidFinishLaunching(_: Notification) {
        if startup.phase == .ready {
            finishApplicationStartup()
        } else {
            startup.didBecomeReady = { [weak self] in
                guard let self else { return }
                startupWindow?.close()
                startupWindow = nil
                constructApplicationModels()
                finishApplicationStartup()
            }
            for window in NSApp.windows where Self.isSwiftUIPlaceholder(window) {
                window.close()
            }
            startupWindow = LegacyImportWindowController(startup: startup)
            startupWindow?.showWindow(nil)
            startupWindow?.window?.center()
            startupWindow?.window?.makeKeyAndOrderFront(nil)
            Task { @MainActor in await startup.begin() }
        }
    }

    private func finishApplicationStartup() {
        guard !normalLaunchReady else { return }
        if !SingleTestInstanceGuard.isRunningUnderXCTest || uiTestSessionDirectory != nil {
            textFilterMenu.start(in: coordinator.commandsDirectory)
        }
        normalLaunchReady = true
        // Commands become available after migration, including while Welcome is open.
        defer { scheduleCommandServerStart() }
        startUpdateChannelIfPermitted()
        themeCatalog.start()
        NSWindow.allowsAutomaticWindowTabbing = true
        applyThemeAppearanceOverride()

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemAppearanceChanged),
            name: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil
        )

        // Close only windows explicitly marked by the empty startup scene.
        // A missing document delegate does not establish ownership of a window.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            for window in NSApp.windows where Self.isSwiftUIPlaceholder(window) {
                window.close()
            }
        }

        let hasQueuedDocuments = !Self.regularDocumentURLs(startupOpenURLs).isEmpty
        if shouldShowFirstRun, launchURLs.isEmpty, launchFolderURL == nil, !hasQueuedDocuments {
            coordinator.showFirstRunWindow { [weak self] openedDocument in
                guard let self else { return }
                defaults.set(true, forKey: Self.hasCompletedFirstRunKey)
                proceedWithNormalLaunch(documentAlreadyOpened: openedDocument)
            }
        } else {
            hasPendingDocumentOpen = hasQueuedDocuments
            proceedWithNormalLaunch()
        }
        let queued = startupOpenURLs
        startupOpenURLs = []
        if !queued.isEmpty {
            openRequestedDocuments(queued)
        }
    }

    private static let startupPlaceholderIdentifier = NSUserInterfaceItemIdentifier(
        "app.mostlytext.startup-placeholder"
    )

    /// Only the empty scene's attached view grants startup cleanup authority.
    /// A managed window remains protected even if its identifier is stale.
    static func markSwiftUIPlaceholder(_ window: NSWindow) {
        guard !isManagedWindow(window) else { return }
        window.identifier = startupPlaceholderIdentifier
    }

    static func isSwiftUIPlaceholder(_ window: NSWindow) -> Bool {
        window.identifier == startupPlaceholderIdentifier && !isManagedWindow(window)
    }

    private static func isManagedWindow(_ window: NSWindow) -> Bool {
        window.delegate is WindowController || window.delegate is FirstRunWindowController
            || window.delegate is LegacyImportWindowController
    }

    /// The app's ordinary launch behavior: open files/folders passed on the
    /// command line, start a new document, or restore the prior session.
    /// Runs on every launch except a first-ever one, where it instead runs
    /// once the first-run welcome window is dismissed.
    ///
    /// `documentAlreadyOpened` is true when that welcome window's choice has
    /// already opened a document: launch then does not open an untitled
    /// document of its own (the saved session, if any, is still restored).
    private func proceedWithNormalLaunch(documentAlreadyOpened: Bool = false) {
        if !launchURLs.isEmpty {
            Task { @MainActor in
                await coordinator.restoreUnsavedSessionTabs()
                for url in launchURLs {
                    await coordinator.openDocument(at: url)
                }
                if let launchFolderURL {
                    coordinator.openFolder(launchFolderURL)
                }
            }
        } else if let launchFolderURL {
            Task { @MainActor in
                await coordinator.restoreUnsavedSessionTabs()
                await coordinator.ensureWindowExistsForReopen()
                coordinator.openFolder(launchFolderURL)
            }
        } else if appSettings.general.launchBehavior == .startWithNewDocument {
            if !documentAlreadyOpened {
                coordinator.newDocument()
            }
            Task { @MainActor in await coordinator.restoreUnsavedSessionTabs() }
        } else {
            // Scheduled synchronously so the tracked restore task exists before
            // any reopen event can be handled; the grace delay inside gives
            // `application(_:open:)` a few run-loop ticks to arrive first.
            // A document the welcome window already opened must not discard a real saved session (only the empty-
            // session fallback, which would add a second Untitled tab, is skipped).
            coordinator.scheduleSessionRestore(createsUntitledWhenEmpty: !documentAlreadyOpened) { [weak self] in
                self?.hasPendingDocumentOpen ?? false
            }
        }
    }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard normalLaunchReady else {
            startupWindow?.showWindow(nil)
            startupWindow?.window?.makeKeyAndOrderFront(nil)
            return false
        }
        if !flag {
            Task { @MainActor in
                await coordinator.ensureWindowExistsForReopen()
            }
        }
        // False: the coordinator handles the reopen itself. Returning true let SwiftUI's
        // WindowGroup also create its (empty) placeholder window — the launch-time cleanup
        // that closes those runs only once — so a Dock click left a stray blank window
        // beside the document window.
        return false
    }

    /// SwiftUI's application delegate forwards external opens using the URL callback.
    func application(_: NSApplication, open urls: [URL]) {
        openRequestedDocuments(urls)
    }

    private func openRequestedDocuments(_ urls: [URL]) {
        guard normalLaunchReady else {
            startupOpenURLs.append(contentsOf: urls)
            return
        }
        // AppKit also routes bare launch-argument paths (such as the
        // `-sessionDir` value under UI testing) and folder drops through this
        // handler. Only regular files count as document opens; anything else
        // must not suppress the session restore.
        let fileURLs = Self.regularDocumentURLs(urls)
        guard !fileURLs.isEmpty else { return }
        hasPendingDocumentOpen = true
        Task { @MainActor in
            await coordinator.settleLaunchRestoration()
            for url in fileURLs {
                await coordinator.openDocument(at: url)
            }
        }
    }
}

extension NSAppearance {
    var themeAppearance: ThemeAppearance {
        if bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
            return .dark
        }
        return .light
    }
}

private extension AppDelegate {
    func configureSessionStores(_ launchRecovery: SessionRecovery?) {
        if let sessionDir = uiTestSessionDirectory {
            sessionStore = WorkspaceSessionStore(fileURL: sessionDir.appendingPathComponent("session.json"))
            recoveryBuffer = RecoveryBuffer(recoveryDirectory: sessionDir.appendingPathComponent(
                "recovery",
                isDirectory: true
            ))
            workspaceStateStore = WorkspaceStateStore(defaults: defaults)
        } else if let locations = startup.locations {
            sessionStore = WorkspaceSessionStore(fileURL: locations.session)
            guard let launchRecovery else { preconditionFailure("Startup must admit draft recovery") }
            recoveryBuffer = launchRecovery.buffer
            guard let workspaceDefaults = UserDefaults(suiteName: ApplicationStorageLocations.workspaceDomain) else {
                preconditionFailure("The compiled workspace domain must be available")
            }
            workspaceStateStore = WorkspaceStateStore(defaults: workspaceDefaults)
        } else {
            sessionStore = WorkspaceSessionStore()
            recoveryBuffer = .shared
            workspaceStateStore = WorkspaceStateStore()
        }
    }
}
