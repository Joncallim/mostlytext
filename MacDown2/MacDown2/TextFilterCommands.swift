import AppKit
import FileCore
import TextFilters

/// The native Commands menu refreshes its user scripts before AppKit displays it.
@MainActor
final class TextFilterCommands: NSObject, NSMenuDelegate, NSMenuItemValidation {
    private let coordinator: WindowCoordinator
    private let menuBarItem: NSMenuItem

    init(coordinator: WindowCoordinator) {
        self.coordinator = coordinator
        let title = String(localized: "Commands")
        let menu = NSMenu(title: title)
        menuBarItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        super.init()
        menuBarItem.submenu = menu
        menu.delegate = self
        populate(menu, commands: TextFilterCommandDiscovery.discoverCommands(in: coordinator.commandsDirectory))
    }

    /// SwiftUI may replace the main menu as its active scene changes. Insert
    /// only our own item and leave the framework's menu delegates untouched.
    func install(in mainMenu: NSMenu, before windowsMenu: NSMenu) {
        guard menuBarItem.menu !== mainMenu else { return }
        let index = mainMenu.indexOfItem(withSubmenu: windowsMenu)
        guard index >= 0 else { return }
        menuBarItem.menu?.removeItem(menuBarItem)
        mainMenu.insertItem(menuBarItem, at: index)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateFilterRows(in: menu, properties: menu.propertiesToUpdate)
    }

    func updateFilterRows(in menu: NSMenu, properties: NSMenu.Properties) {
        // Key-equivalent lookup can call this delegate without asking for titles.
        guard properties.contains(.propertyItemTitle) else { return }
        let commands = TextFilterCommandDiscovery.discoverCommands(in: coordinator.commandsDirectory)
        let visible = menu.items.compactMap { $0.representedObject as? TextFilterCommand }
        if commands != visible {
            populate(menu, commands: commands)
        }
    }

    private func populate(_ menu: NSMenu, commands: [TextFilterCommand]) {
        menu.removeAllItems()
        let palette = menu.addItem(
            withTitle: String(localized: "Command Palette…"), action: #selector(togglePalette(_:)), keyEquivalent: "p"
        )
        palette.target = self
        palette.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())

        if commands.isEmpty {
            let placeholder = NSMenuItem(
                title: String(localized: "No Commands Installed"),
                action: nil,
                keyEquivalent: ""
            )
            placeholder.isEnabled = false
            menu.addItem(placeholder)
        } else {
            for command in commands {
                let item = menu.addItem(withTitle: command.name, action: #selector(runFilter(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = command
                item.setAccessibilityIdentifier("textFilterCommand.\(command.id)")
            }
        }

        menu.addItem(.separator())
        menu.addItem(
            withTitle: String(localized: "Show Commands Folder"), action: #selector(showCommandsFolder(_:)),
            keyEquivalent: ""
        ).target = self
        menu.addItem(
            withTitle: String(localized: "Add Example Scripts"), action: #selector(addExampleScripts(_:)),
            keyEquivalent: ""
        ).target = self
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.action != #selector(runFilter(_:)) || coordinator.textFilterCoordinator.canRunTextFilters
    }

    @objc private func togglePalette(_: NSMenuItem) {
        coordinator.toggleCommandPalette()
    }

    @objc private func runFilter(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? TextFilterCommand else { return }
        Task { await coordinator.textFilterCoordinator.run(command) }
    }

    @objc private func showCommandsFolder(_: NSMenuItem) {
        // Discovery also creates the directory if it doesn't exist yet.
        let directory = coordinator.commandsDirectory
        _ = TextFilterCommandDiscovery.discoverCommands(in: directory)
        NSWorkspace.shared.open(directory)
    }

    @objc private func addExampleScripts(_: NSMenuItem) {
        let result = BundledExampleScripts.install(into: coordinator.commandsDirectory)
        Self.presentAddExampleScriptsResult(result)
    }

    /// Report partial or failed writes separately from an already installed set.
    /// This command does not have an originating document window for a sheet.
    private static func presentAddExampleScriptsResult(_ result: BundledExampleScripts.InstallResult) {
        let alert = NSAlert()
        if result.hadFailure {
            alert.alertStyle = .warning
            alert.messageText = result.installedCount > 0
                ? String(localized: "Some Example Scripts Couldn't Be Added")
                : String(localized: "Couldn't Add Example Scripts")
            alert.informativeText = String(
                localized: "Check that MostlyText can write to the Commands folder, then try again."
            )
        } else if result.installedCount > 0 {
            alert.alertStyle = .informational
            alert.messageText = installedExamplesTitle(count: result.installedCount)
            alert.informativeText = String(localized: "They're now listed in the Commands menu.")
        } else {
            alert.alertStyle = .informational
            alert.messageText = String(localized: "Example Scripts Already Installed")
            alert.informativeText = String(
                localized: "Nothing new to add — see \"Show Commands Folder\" for what's there."
            )
        }
        alert.runModal()
    }

    static func installedExamplesTitle(count: Int, bundle: Bundle = .main, locale: Locale = .current) -> String {
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return String(AttributedString(
            localized: "^[Added \(count) Example Script](inflect: true)", bundle: bundle, locale: locale
        ).characters)
    }
}

extension AppDelegate {
    func applicationDidUpdate(_ notification: Notification) {
        guard normalLaunchReady,
              let application = notification.object as? NSApplication,
              let mainMenu = application.mainMenu,
              let windowsMenu = application.windowsMenu else { return }
        textFilterCommands.install(in: mainMenu, before: windowsMenu)
    }
}
