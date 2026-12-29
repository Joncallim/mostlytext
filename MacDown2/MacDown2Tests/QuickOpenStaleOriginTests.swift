import AppKit
import AppSettings
import EditorCore
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import SwiftUI
import Testing
import TextSearch
import Themes
import Workspace

/// The panel belongs to the window and folder request that opened it.
/// Row and query lifetimes are exercised separately in QuickOpenModelTests.
@MainActor
@Suite("Quick Open stale origin")
struct QuickOpenStaleOriginTests {
    private static func makeCoordinatorAndController() -> (WindowCoordinator, WindowController) {
        let preferences = FileTreePreferences.isolated()
        let coordinator = WindowCoordinator(
            sessionStore: SessionViewStateRoundTripTests.MemorySessionStore(),
            recoveryBuffer: .isolatedForTest(),
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: AppSettingsModel(),
            workspaceStateStore: TestWorkspaceStateStore()
        )
        let controller = WindowController(
            model: coordinator.makeWindowModel(),
            coordinator: coordinator,
            themeController: coordinator.themeController,
            grammarRegistry: coordinator.grammarRegistry,
            fileTreePreferences: preferences
        )
        coordinator.controllers = [controller]
        return (coordinator, controller)
    }

    @Test func emptySearchLeavesRoomForTheNextSetOfRows() throws {
        let (coordinator, controller) = Self.makeCoordinatorAndController()
        let panels = [
            QuickOpenPanel(
                coordinator: coordinator, originController: controller, index: controller.workspaceFileIndex
            ),
            CommandPalettePanel(
                coordinator: coordinator, originController: controller, appCommands: [], discoverTextFilters: { [] }
            ),
            SnippetPickerPanel(
                coordinator: coordinator, originController: controller, snippets: [], locale: Locale(identifier: "fr")
            ),
        ] as [NSPanel]
        defer { panels.forEach { $0.close() } }
        for panel in panels {
            let view = try #require(panel.contentView)
            view.layoutSubtreeIfNeeded()
            #expect(view.fittingSize.height >= 280, "Empty results collapsed \(type(of: panel))")
        }
    }

    @Test func closingTheOriginWindowDismissesTheOpenPanelAndDoesNotBlockItsDeallocation() {
        let (coordinator, controller) = Self.makeCoordinatorAndController()
        weak var weakPanel: QuickOpenPanel?
        autoreleasepool {
            var panel: QuickOpenPanel? = QuickOpenPanel(
                coordinator: coordinator,
                originController: controller,
                index: controller.workspaceFileIndex
            )
            coordinator.quickOpen = panel
            weakPanel = panel
            #expect(coordinator.quickOpen != nil)

            // The same call every real close path makes
            // (`WindowController+Close.swift`) before actually closing the
            // window.
            coordinator.removeController(controller)

            #expect(coordinator.quickOpen == nil)
            panel = nil
        }

        // `close()` releases the window through AppKit's autorelease pool
        // rather than deallocating it inline, so the pool above — not just
        // dropping the local reference — is what proves nothing else (in
        // particular, nothing keyed off the now-closed `controller`) still
        // keeps the panel alive.
        #expect(weakPanel == nil)
    }

    @Test func removingAnUnrelatedControllerLeavesTheOpenPanelAlone() {
        let (coordinator, controller) = Self.makeCoordinatorAndController()
        let other = WindowController(
            model: coordinator.makeWindowModel(),
            coordinator: coordinator,
            themeController: coordinator.themeController,
            grammarRegistry: coordinator.grammarRegistry,
            fileTreePreferences: coordinator.fileTreePreferences
        )
        coordinator.controllers.append(other)
        let panel = QuickOpenPanel(
            coordinator: coordinator,
            originController: controller,
            index: controller.workspaceFileIndex
        )
        coordinator.quickOpen = panel

        coordinator.removeController(other)

        #expect(coordinator.quickOpen === panel)
    }

    // MARK: - The origin's folder root changes without the window closing

    // A follow-up independent review of this fix flagged that the two
    // tests above only cover `removeController`'s own guard (the window
    // closing) — the actual bug this slice's second review round found and
    // fixed (`WindowController.setFileTreeRoot` calling
    // `closeQuickOpenIfOrigin`) had no permanent regression test of its
    // own. These three close that gap.

    @Test func switchingTheOriginsFolderRootClosesTheOpenPanel() async throws {
        let (coordinator, controller) = Self.makeCoordinatorAndController()
        let firstRoot = try Self.makeTempDirectory()
        let secondRoot = try Self.makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: firstRoot)
            try? FileManager.default.removeItem(at: secondRoot)
        }
        await controller.setFileTreeRoot(firstRoot)
        let panel = QuickOpenPanel(
            coordinator: coordinator,
            originController: controller,
            index: controller.workspaceFileIndex
        )
        coordinator.quickOpen = panel

        await controller.setFileTreeRoot(secondRoot)

        #expect(coordinator.quickOpen == nil)
    }

    @Test func closingTheOriginsFolderRootClosesTheOpenPanel() async throws {
        let (coordinator, controller) = Self.makeCoordinatorAndController()
        let root = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        await controller.setFileTreeRoot(root)
        let panel = QuickOpenPanel(
            coordinator: coordinator,
            originController: controller,
            index: controller.workspaceFileIndex
        )
        coordinator.quickOpen = panel

        await controller.setFileTreeRoot(nil)

        #expect(coordinator.quickOpen == nil)
    }

    @Test func switchingAnUnrelatedControllersFolderRootLeavesTheOpenPanelAlone() async throws {
        let (coordinator, controller) = Self.makeCoordinatorAndController()
        let other = WindowController(
            model: coordinator.makeWindowModel(),
            coordinator: coordinator,
            themeController: coordinator.themeController,
            grammarRegistry: coordinator.grammarRegistry,
            fileTreePreferences: coordinator.fileTreePreferences
        )
        coordinator.controllers.append(other)
        let panel = QuickOpenPanel(
            coordinator: coordinator,
            originController: controller,
            index: controller.workspaceFileIndex
        )
        coordinator.quickOpen = panel

        let otherRoot = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: otherRoot) }
        await other.setFileTreeRoot(otherRoot)

        #expect(coordinator.quickOpen === panel)
    }

    private static func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

/// A wheel scroll changes the visible rows without changing the keyboard selection.
/// Keep enough matches on both sides of the query change to avoid natural clamping.
extension QuickOpenStaleOriginTests {
    private static var pickerTitles: [String] {
        (0 ..< 60).map { "\($0.isMultiple(of: 2) ? "Item" : "Match") \($0)" }
    }

    @Test(arguments: [false, true])
    func quickOpenShowsTheReturnTargetAfterFilteringAScrolledList(clearImmediately: Bool) async throws {
        let paths = Self.pickerTitles.map { IndexedPath(relativePath: $0, basename: $0) }
        let model = QuickOpenModel { query in
            let results = paths.filter { query.isEmpty || $0.basename.hasPrefix(query) }
            return .init(paths: results, isUnavailable: false)
        }
        defer { model.close() }
        let submission = QuickOpenSubmission(model: model, onOpen: { _ in false }, onDismiss: {})
        let view = QuickOpenView(model: model, submission: submission, onDismiss: {})
        try await checkScroll(view, resultCount: clearImmediately ? 60 : 30) { table in
            // A background index update with the same selection is not a filter edit.
            let before = model.displayedEditGeneration
            model.refresh()
            await model.pendingQueryForTesting?.value
            table.layoutSubtreeIfNeeded()
            #expect(model.displayedEditGeneration == before)
            #expect(!table.visibleRect.intersects(table.rect(ofRow: 0)))

            model.query = "Match"
            if clearImmediately {
                // Supersede the queued lookup on the same actor before it can publish.
                model.query = ""
            }
            #expect(model.selectedResult == nil)
            await model.pendingQueryForTesting?.value
        }
        #expect(model.selectedResult?.path.basename == (clearImmediately ? "Item 0" : "Match 1"))
    }

    @Test func snippetsShowTheReturnTargetAfterFilteringAScrolledList() async throws {
        let model = SnippetPickerModel(snippets: Self.pickerTitles.map { Snippet(id: $0, name: $0, body: "X") })
        let view = SnippetPickerView(model: model, onInsert: { _ in false }, onDismiss: {})
        try await checkScroll(view) { _ in model.query = "Match" }
        #expect(model.selectedSnippet?.name == "Match 1")
    }

    @Test func commandsShowTheReturnTargetAfterFilteringAScrolledList() async throws {
        let (coordinator, controller) = Self.makeCoordinatorAndController()
        defer { controller.close() }
        let model = CommandPaletteModel(appCommands: Self.pickerTitles.map { title in
            AppPaletteCommand(id: title, title: title) { _, _ in }
        }, discoverTextFilters: { [] })
        let view = CommandPaletteView(
            model: model,
            coordinator: coordinator,
            originController: controller,
            onDismiss: {}
        )
        try await checkScroll(view) { _ in model.query = "Match" }
        #expect(model.selectedIndex == 0)
        #expect(model.rows.first?.title == "Match 1")
    }

    private func checkScroll(
        _ view: some View,
        resultCount: Int = 30,
        filter: (NSTableView) async -> Void
    ) async throws {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 480, height: 360),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        window.orderFront(nil)
        let table = try await waitForRows(60, in: host)
        table.scrollRowToVisible(20)
        table.layoutSubtreeIfNeeded()
        try #require(!table.visibleRect.intersects(table.rect(ofRow: 0)))
        await filter(table)
        _ = try await waitForRows(resultCount, in: host, showing: 0)
    }

    private func waitForRows(_ count: Int, in host: NSView, showing index: Int? = nil) async throws -> NSTableView {
        func findTable(_ parent: NSView) -> NSTableView? {
            if let table = parent as? NSTableView {
                return table
            }
            for child in parent.subviews {
                if let result = findTable(child) {
                    return result
                }
            }
            return nil
        }
        let deadline = ContinuousClock.now + .seconds(3)
        repeat {
            host.layoutSubtreeIfNeeded()
            if let table = findTable(host), table.numberOfRows == count, !table.visibleRect.isEmpty,
               index.map({ table.visibleRect.contains(table.rect(ofRow: $0)) }) ?? true {
                return table
            }
            try await Task.sleep(for: .milliseconds(10))
        } while ContinuousClock.now < deadline
        let table = try #require(findTable(host))
        try #require(table.numberOfRows == count)
        if let index {
            #expect(table.visibleRect.contains(table.rect(ofRow: index)), "Return target outside the visible rows")
        }
        return table
    }
}
