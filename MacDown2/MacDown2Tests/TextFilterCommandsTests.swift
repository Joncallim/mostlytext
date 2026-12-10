import AppKit
import AppSettings
import FileCore
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import Testing
import TextFilters
import Themes
import Workspace

@MainActor
@Suite("Native Commands menu")
struct TextFilterCommandsTests {
    @Test func eachMenuUpdateReflectsInstallationPermissionChangesAndRemoval() throws {
        let directory = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let commands = makeCommands(in: directory)
        let (mainMenu, windowsMenu) = makeMainMenu()
        commands.install(in: mainMenu, before: windowsMenu)
        let menu = try #require(mainMenu.item(at: 0)?.submenu)
        let delegate = try #require(menu.delegate)
        let ownsDelegate = (delegate as AnyObject) === commands
        #expect(ownsDelegate)

        let scripts = directory.appendingPathComponent("Commands", isDirectory: true)
        try FileManager.default.removeItem(at: scripts)
        commands.updateFilterRows(in: menu, properties: [.propertyItemKeyEquivalent, .propertyItemEnabled])
        #expect(!FileManager.default.fileExists(atPath: scripts.path))
        #expect(menu.items.contains { $0.title == String(localized: "No Commands Installed") })

        let added = BundledExampleScripts.install(into: scripts)
        #expect(added.installedCount == 2)
        #expect(!added.hadFailure)
        let script = scripts.appendingPathComponent("refresh_probe.sh")
        try "#!/bin/sh\nexit 1\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: script.path)
        commands.updateFilterRows(in: menu, properties: [.propertyItemKeyEquivalent, .propertyItemEnabled])
        #expect(filterIDs(in: menu).isEmpty)

        commands.updateFilterRows(in: menu, properties: [.propertyItemTitle, .propertyItemKeyEquivalent])
        #expect(filterIDs(in: menu) == ["sort_lines.sh", "uppercase_selection.sh"])
        #expect(!menu.items.contains { $0.title == String(localized: "No Commands Installed") })

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        commands.updateFilterRows(in: menu, properties: [.propertyItemTitle])
        #expect(filterIDs(in: menu) == ["refresh_probe.sh", "sort_lines.sh", "uppercase_selection.sh"])
        let filter = try #require(menu.items.first { $0.title == "Refresh Probe" })
        #expect(!commands.validateMenuItem(filter), "Filters cannot execute without a live editor")

        for url in try FileManager.default.contentsOfDirectory(at: scripts, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: url)
        }
        commands.updateFilterRows(in: menu, properties: [.propertyItemTitle])
        #expect(filterIDs(in: menu).isEmpty)
        #expect(menu.items.contains { $0.title == String(localized: "No Commands Installed") })
    }

    @Test func menuReinstallsWithoutDuplicatesAfterTheMainMenuChanges() throws {
        let directory = try TextFilterCoordinatorTests.makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let commands = makeCommands(in: directory)
        let (firstMainMenu, firstWindowsMenu) = makeMainMenu()
        commands.install(in: firstMainMenu, before: firstWindowsMenu)
        commands.install(in: firstMainMenu, before: firstWindowsMenu)
        let item = try #require(firstMainMenu.item(at: 0))
        let menu = try #require(item.submenu)
        let palette = try #require(menu.item(at: 0))
        #expect(firstMainMenu.items.count == 2)
        #expect(firstMainMenu.item(at: 1)?.submenu === firstWindowsMenu)
        #expect(palette.keyEquivalent == "p")
        #expect(palette.keyEquivalentModifierMask == [.command, .shift])

        let (secondMainMenu, secondWindowsMenu) = makeMainMenu()
        commands.install(in: secondMainMenu, before: secondWindowsMenu)
        #expect(firstMainMenu.items.count == 1)
        #expect(firstMainMenu.item(at: 0)?.submenu === firstWindowsMenu)
        #expect(secondMainMenu.items.count == 2)
        #expect(secondMainMenu.item(at: 0) === item)
        #expect(secondMainMenu.item(at: 1)?.submenu === secondWindowsMenu)

        secondMainMenu.removeItem(item)
        commands.install(in: secondMainMenu, before: secondWindowsMenu)
        #expect(secondMainMenu.items.count == 2)
        #expect(secondMainMenu.item(at: 0) === item)
    }

    private func filterIDs(in menu: NSMenu) -> [String] {
        menu.items.compactMap { ($0.representedObject as? TextFilterCommand)?.id }
    }

    private func makeMainMenu() -> (NSMenu, NSMenu) {
        let root = NSMenu()
        let window = NSMenu(title: "Window")
        root.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = window
        return (root, window)
    }

    private func makeCommands(in directory: URL) -> TextFilterCommands {
        let preferences = FileTreePreferences()
        let coordinator = WindowCoordinator(
            sessionStore: WorkspaceSessionStore(fileURL: directory.appendingPathComponent("session.json")),
            recoveryBuffer: RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("recovery")),
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: AppSettingsModel(),
            commandsDirectory: directory.appendingPathComponent("Commands", isDirectory: true)
        )
        return TextFilterCommands(coordinator: coordinator)
    }
}
