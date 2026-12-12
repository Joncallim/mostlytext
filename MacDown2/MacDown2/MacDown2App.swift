import AppSettings
import SwiftUI
import Themes

@main
struct MacDown2App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        ApplicationScenes(appDelegate: appDelegate, textFilterMenu: appDelegate.textFilterMenu)
    }
}

/// Observe deferred migration readiness where scenes and commands consume it.
/// The delegate adaptor owns lifetime; it does not observe this App's captured values.
private struct ApplicationScenes: Scene {
    @ObservedObject var appDelegate: AppDelegate
    @ObservedObject var textFilterMenu: TextFilterMenuCatalog

    var body: some Scene {
        let ready = appDelegate.normalLaunchReady
        let filters = textFilterMenu.commands
        WindowGroup {
            StartupPlaceholderView()
                .frame(width: 0, height: 0)
        }
        // The delegate selects migration, Welcome and document windows. An
        // automatic placeholder would persist frame state before migration.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        // Finder opens belong to the application delegate and the AppKit
        // document windows. None of these SwiftUI scenes is a document target.
        .handlesExternalEvents(matching: [])
        .commands {
            if ready, let themeController = appDelegate.themeController {
                WorkspaceCommands(themeController: themeController)
                TextFilterCommands(commands: filters, catalog: textFilterMenu)
                AboutCommands()
                UpdateCommands(updateChannel: appDelegate.updateChannel)
            }
        }
        .environment(\.windowCoordinator, ready ? appDelegate.coordinator : nil)
        .environment(\.themeController, ready ? appDelegate.themeController : nil)
        .environment(\.appSettings, ready ? appDelegate.appSettings : nil)

        Window("About MostlyText", id: "about") {
            AboutMostlyTextView()
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .handlesExternalEvents(matching: [])

        Window("Open Source Licenses", id: "licenses") {
            LicenseNoticesView()
        }
        .defaultSize(width: 760, height: 600)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .handlesExternalEvents(matching: [])

        Settings {
            Group {
                if ready {
                    SettingsView()
                } else {
                    ApplicationMigrationView(startup: appDelegate.startup)
                }
            }
            .environment(\.appSettings, ready ? appDelegate.appSettings : nil)
            .environment(\.windowCoordinator, ready ? appDelegate.coordinator : nil)
            .environment(\.themeController, ready ? appDelegate.themeController : nil)
            .environment(\.themeCatalog, appDelegate.themeCatalog)
        }
    }
}
