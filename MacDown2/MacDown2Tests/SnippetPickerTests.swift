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

/// EPIC-22 §6.18, Slice 9e — picker model logic and the coordinator-level
/// insert path (origin targeting, clipboard, one undo step).
@MainActor
@Suite("SnippetPicker")
struct SnippetPickerTests {
    @Test func skippedSnippetNoticeUsesTheActualNumberOfInvalidEntries() throws {
        for (invalid, english, french) in [
            (1, "1 entry in snippets.json was skipped.", "1 entrée de snippets.json a été ignorée."),
            (2, "2 entries in snippets.json were skipped.", "2 entrées de snippets.json ont été ignorées."),
        ] {
            let entries = Array(repeating: "{}", count: invalid).joined(separator: ",")
            let data = Data(#"{"version":1,"snippets":[\#(entries)]}"#.utf8)
            let library = try JSONDecoder().decode(SnippetLibrary.self, from: data)
            #expect(library.skippedCount == invalid)
            for (language, expected) in [("en", english), ("fr", french)] {
                let locale = Locale(identifier: language)
                #expect(WindowCoordinator.snippetNotice(for: .loaded(library), locale: locale) == expected)
            }
        }
    }

    private static let snippets = [
        Snippet(id: "a", name: "Alpha Block", body: "A"),
        Snippet(id: "b", name: "Beta Link", body: "B"),
        Snippet(id: "c", name: "Gamma Block", body: "C"),
    ]

    @Test func emptyQueryShowsEverything() {
        let model = SnippetPickerModel(snippets: Self.snippets)
        #expect(model.results.map(\.id) == ["a", "b", "c"])
        #expect(model.selectedSnippet?.id == "a")
    }

    @Test func queryFiltersAndResetsSelection() {
        let model = SnippetPickerModel(snippets: Self.snippets)
        model.moveSelection(by: 2)
        model.query = "block"
        #expect(model.results.map(\.id) == ["a", "c"])
        #expect(model.selectedIndex == 0)
    }

    @Test func selectionWrapsBothWays() {
        let model = SnippetPickerModel(snippets: Self.snippets)
        model.moveSelection(by: -1)
        #expect(model.selectedSnippet?.id == "c")
        model.moveSelection(by: 1)
        #expect(model.selectedSnippet?.id == "a")
    }

    @Test func noMatchLeavesNothingSelectedAndMovementIsANoOp() {
        let model = SnippetPickerModel(snippets: Self.snippets)
        model.query = "zzz"
        model.moveSelection(by: 1)
        #expect(model.results.isEmpty)
        #expect(model.selectedSnippet == nil)
    }

    private struct Fixture {
        let coordinator: WindowCoordinator
        let controller: WindowController
        let system: EditorTextSystem
    }

    private func makeFixture(text: String) throws -> Fixture {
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
        let model = coordinator.makeWindowModel()
        model.tabStore.newTab(document: FileDocument(text: text, recoveryBuffer: coordinator.recoveryBuffer))
        let tabID = try #require(model.tabStore.activeTab).id
        let controller = WindowController(
            model: model,
            coordinator: coordinator,
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences
        )
        coordinator.controllers = [controller]
        let system = try #require(controller.editorStore.existingSystem(for: tabID.uuidString))
        system.setAwaitingEditorView(false) // these tests drive the system without an EditorView
        return Fixture(coordinator: coordinator, controller: controller, system: system)
    }

    @Test func insertExpandsAtTheOriginEditorAndUndoesInOneStep() throws {
        let fixture = try makeFixture(text: "x")
        let (coordinator, controller, system) = (fixture.coordinator, fixture.controller, fixture.system)
        system.textView.setSelectedRange(NSRange(location: 1, length: 0))
        let snippet = Snippet(id: "t", name: "T", body: "[$0]")

        #expect(coordinator.insertSnippet(snippet, into: controller))
        #expect(system.textView.string == "x[]")
        #expect(system.textView.selectedRange() == NSRange(location: 2, length: 0))
        system.textView.undoManager?.undo()
        #expect(system.textView.string == "x")
    }

    @Test func userSnippetsMergeWithBuiltInsAndScopeToTheFormat() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SnippetStore(fileURL: directory.appendingPathComponent("snippets.json"))
        try store.save(SnippetLibrary(snippets: [
            Snippet(id: "u1", name: "Only JSON", body: "{}", scopes: ["json"]),
        ]))
        let coordinator = try makeFixture(text: "").coordinator

        let markdown = coordinator.availableSnippets(formatID: "markdown", store: store)
        let json = coordinator.availableSnippets(formatID: "json", store: store)

        #expect(markdown.contains { $0.id == "builtin.markdown.table" || $0.id.hasPrefix("builtin.markdown") })
        #expect(!markdown.contains { $0.id == "u1" })
        #expect(json.map(\.id) == ["u1"])
    }

    @Test func unreadableSnippetFileOffersOnlyBuiltInsAndIsNotRewritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("snippets.json")
        try Data("not json".utf8).write(to: url)
        let coordinator = try makeFixture(text: "").coordinator

        let offered = coordinator.availableSnippets(formatID: "markdown", store: SnippetStore(fileURL: url))

        #expect(!offered.isEmpty)
        #expect(try String(contentsOf: url, encoding: .utf8) == "not json")
    }

    @Test func insertIsRefusedWhenTheActiveTabChangedSinceThePickerOpened() throws {
        let fixture = try makeFixture(text: "x")
        let openedFor = try SnippetOrigin(#require(fixture.controller.model.tabStore.activeTab))
        fixture.controller.model.tabStore.newTab(
            document: FileDocument(text: "other", recoveryBuffer: fixture.coordinator.recoveryBuffer)
        )

        let inserted = fixture.coordinator.insertSnippet(
            Snippet(id: "t", name: "T", body: "!"),
            into: fixture.controller,
            expecting: openedFor
        )

        #expect(!inserted)
        #expect(fixture.system.textView.string == "x")
    }

    @Test func refusesASnippetOutsideTheCurrentSyntaxBeforeEditing() throws {
        let fixture = try makeFixture(text: "x")
        let tab = try #require(fixture.controller.model.tabStore.activeTab)
        let selection = fixture.system.selectionSet
        let undo = fixture.system.textView.undoManager?.canUndo
        let inserted = fixture.coordinator.insertSnippet(
            Snippet(id: "t", name: "T", body: "!", scopes: ["json"]),
            into: fixture.controller, expecting: SnippetOrigin(tab)
        )
        #expect(!inserted)
        #expect(fixture.system.textView.string == "x")
        #expect(fixture.system.selectionSet == selection)
        #expect(fixture.system.textView.undoManager?.canUndo == undo)
    }

    enum Change: CaseIterable, Sendable { case syntax, epoch, document }

    @Test(arguments: Change.allCases)
    func scopedOriginExpiresInTheSameTab(change: Change) throws {
        let fixture = try makeFixture(text: "x")
        let tabs = fixture.controller.model.tabStore
        let origin = try SnippetOrigin(#require(tabs.activeTab))
        switch change {
        case .syntax:
            tabs.setSyntaxMode("json", for: origin.tabID)
        case .epoch:
            tabs.updateActiveDocument { $0.withFreshRecoveryLifetime() }
        case .document:
            tabs
                .updateActiveDocument { _ in
                    FileDocument(text: "x", recoveryBuffer: fixture.coordinator.recoveryBuffer)
                }
        }
        let active = try #require(tabs.activeTab)
        #expect(active.id == origin.tabID)
        #expect(SnippetOrigin(active) != origin)
        let selection = fixture.system.selectionSet
        let undo = fixture.system.textView.undoManager?.canUndo
        #expect(!fixture.coordinator.insertSnippet(Self.snippets[0], into: fixture.controller, expecting: origin))
        #expect(fixture.system.textView.string == "x")
        #expect(fixture.system.selectionSet == selection)
        #expect(fixture.system.textView.undoManager?.canUndo == undo)
    }

    @Test func multiCaretInsertIsOneUndoStep() throws {
        let fixture = try makeFixture(text: "a\nb")
        fixture.system.selectionSet = EditorSelectionSet(
            ranges: [NSRange(location: 1, length: 0), NSRange(location: 3, length: 0)],
            primaryIndex: 0
        )

        #expect(fixture.coordinator.insertSnippet(Snippet(id: "t", name: "T", body: "<$0>"), into: fixture.controller))
        #expect(fixture.system.textView.string == "a<>\nb<>")
        fixture.system.textView.undoManager?.undo()
        #expect(fixture.system.textView.string == "a\nb")
    }

    @Test func noticeExplainsAnUnusableOrPartiallyUsableSnippetFile() {
        #expect(WindowCoordinator.snippetNotice(for: .missing) == nil)
        #expect(WindowCoordinator.snippetNotice(for: .loaded(SnippetLibrary())) == nil)
        #expect(WindowCoordinator.snippetNotice(for: .unreadable) != nil)
        #expect(WindowCoordinator.snippetNotice(for: .unsupportedVersion(9)) != nil)
    }

    @Test func snippetFileNoticesFollowTheSelectedPanelLocale() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("snippet-notice-locales-\(UUID().uuidString).bundle")
        defer { try? FileManager.default.removeItem(at: root) }
        for (language, prefix) in [("en", "EN"), ("fr", "FR")] {
            let directory = root.appendingPathComponent("Contents/Resources/\(language).lproj")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let values = """
            "snippets.json could not be read; showing built-in snippets only." = "\(prefix)_UNREADABLE";
            "snippets.json is from a newer version; showing built-in snippets only." = "\(prefix)_NEWER";
            "%lld entries in snippets.json were skipped." = "\(prefix)_%lld_SKIPPED";
            """
            try values.write(to: directory.appendingPathComponent("Localizable.strings"),
                             atomically: true, encoding: .utf8)
        }
        let bundle = try #require(Bundle(url: root))
        let partial = try JSONDecoder().decode(SnippetLibrary.self, from: Data("""
        {"version":1,"snippets":[{"id":"bad"}]}
        """.utf8))
        #expect(partial.skippedCount == 1)
        for (language, prefix) in [("en", "EN"), ("fr", "FR")] {
            let locale = Locale(identifier: language)
            #expect(WindowCoordinator.snippetNotice(for: .unreadable, locale: locale, bundle: bundle)
                == "\(prefix)_UNREADABLE")
            #expect(WindowCoordinator.snippetNotice(for: .unsupportedVersion(9), locale: locale, bundle: bundle)
                == "\(prefix)_NEWER")
            #expect(WindowCoordinator.snippetNotice(for: .loaded(partial), locale: locale, bundle: bundle)
                == "\(prefix)_1_SKIPPED")
        }
    }
}

extension SnippetPickerTests {
    private func searchField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable {
            return field
        }
        for child in view.subviews {
            if let field = searchField(in: child) {
                return field
            }
        }
        return nil
    }

    private func focusSearch(in panel: SnippetPickerPanel, using harness: OutlineActionOwnershipTests) async throws {
        // Establish the input target before exercising Return. SwiftUI
        // can attach the field after the panel becomes key in the host.
        let root = try #require(panel.contentView)
        try await harness.waitFor { searchField(in: root) != nil }
        let search = try #require(searchField(in: root))
        try #require(panel.makeFirstResponder(search))
        try await harness.waitFor {
            guard let field = search.currentEditor() as? NSTextView else { return false }
            return panel.isKeyWindow && field.isFieldEditor && field === panel.firstResponder
        }
    }

    @Test(arguments: [UInt16(36), UInt16(76)], [false, true])
    func returnInThePickerReplacesTheSelectionWithoutLosingAnEarlierEdit(keyCode: UInt16,
                                                                         composing: Bool) async throws {
        let harness = OutlineActionOwnershipTests()
        let source = "# Other\n"
        try await harness.withEditor("note.md", text: source) { coordinator, owner, editor, _, _ in
            let window = try #require(owner.window)
            try await harness.prepareEarlierEdit(in: window, editor: editor)
            let history = editor.undoManager
            try #require(owner.model.activeDocument?.text == source + "b")
            let selection = NSRange(location: 2, length: 5)
            editor.selectedRange = selection

            // Use the real search field. A direct insert skips key dispatch
            // and misses the stale binding that discarded the edit and Undo.
            var snippets = [Snippet(id: "choice", name: "Choice", body: "Body 01")]
            if composing {
                snippets.insert(Snippet(id: "other", name: "Another", body: "Wrong"), at: 0)
            }
            let panel = SnippetPickerPanel(
                coordinator: coordinator, originController: owner, snippets: snippets, locale: .current
            )
            panel.animationBehavior = .none
            coordinator.showSnippetPicker(panel)
            defer { panel.close() }
            try await harness.waitFor { panel.isVisible && panel.isKeyWindow }

            try await focusSearch(in: panel, using: harness)
            try #require(editor.selectedRange == selection)
            if composing {
                try await harness.confirmFieldInput("Ch", in: panel, keyCode: keyCode)
                try #require(coordinator.snippetPanel === panel)
                #expect(editor.text == source + "b")
                #expect(editor.selectedRange == selection)
            }
            try harness.sendReturn(to: panel, keyCode: keyCode)
            try await harness.waitFor { coordinator.snippetPanel == nil }
            #expect(editor.text == "# Body 01\nb")
            #expect(owner.model.activeDocument?.text == "# Body 01\nb")
            #expect(editor.selectedRange == NSRange(location: 9, length: 0))
            // undo() closes one outer event group if it is still open.
            try #require(history.groupingLevel <= 1)
            try #require(history.canUndo)
            history.undo()
            try #require(history.groupingLevel == 0)
            #expect(editor.text == source + "b")
            #expect(owner.model.activeDocument?.text == source + "b")
            #expect(editor.selectedRange == selection)
            try #require(history.canUndo)
            history.undo()
            #expect(editor.text == source)
            #expect(owner.model.activeDocument?.text == source)
            #expect(owner.model.activeDocument?.state == .clean)
        }
    }
}
