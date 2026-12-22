import AppKit
import AppSettings
@testable import EditorCore
import FileCore
import FileTree
import Foundation
import Highlighting
import JSONSupport
@testable import MacDown2
import MarkdownEngine
import OutlineUI
import Preview
import SwiftUI
import Testing
import Themes
import Workspace

/// Regression coverage for the mounted editor's final async-find publication
/// guard. The coordinator-only test proves the revision changes; this test
/// calls the production `applyFindHighlights` method against a real mounted
/// `EditorView` and proves the guard protects the live selection.
@MainActor
@Suite("Document editor find navigation")
struct DocumentEditorFindNavigationTests {
    private static func waitForSignal(
        _ stream: AsyncStream<Void>,
        timeout: Duration = .seconds(2)
    ) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                var iterator = stream.makeAsyncIterator()
                return await iterator.next() != nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
    }

    private static func makeCoordinator() -> WindowCoordinator {
        let preferences = FileTreePreferences()
        return WindowCoordinator(
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: preferences,
            recentFolderRoots: RecentFolderRoots(preferences: preferences),
            recentFileDocuments: RecentFileDocuments(preferences: preferences),
            appSettings: AppSettingsModel()
        )
    }

    private static func makeSplit(
        model: WorkspaceModel,
        tab: WorkspaceTab,
        text: String,
        editorStore: EditorTextSystemStore,
        findStore: EditorFindModelStore,
        binding: Binding<String>? = nil
    ) -> DocumentEditorSplitView {
        DocumentEditorSplitView(
            model: model,
            document: tab.document,
            tab: tab,
            identity: tab.id.uuidString,
            text: binding ?? .constant(text),
            editorStore: editorStore,
            findStore: findStore,
            highlightStore: SyntaxHighlightStore(registry: GrammarRegistry()),
            parseStore: MarkdownParseStore(debounce: .zero),
            jsonAnalysisStore: JSONAnalysisStore(debounce: .zero),
            themeController: ThemeController(),
            scrollController: ScrollSyncController(),
            outlineController: OutlineController()
        )
    }

    /// Hosts `rootView` in a real key window so the editor mounts through
    /// `makeNSView`; the caller closes the window.
    private static func mountInWindow(_ rootView: AnyView) -> (NSHostingView<AnyView>, NSWindow) {
        let hosting = NSHostingView(rootView: rootView)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 300),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        hosting.layoutSubtreeIfNeeded()
        return (hosting, window)
    }

    /// The Find bar wired exactly as the split view wires it: published
    /// matches go through the production `applyFindHighlights`, then the
    /// returned stream yields once per publication.
    private static func makeFindBar(
        findModel: EditorFindModel,
        text: String,
        system: EditorTextSystem,
        split: DocumentEditorSplitView,
        coordinator: WindowCoordinator
    ) -> (FindBarView, AsyncStream<Void>) {
        let published = AsyncStream<Void>.makeStream()
        let findBar = FindBarView(
            model: findModel,
            recentQueries: split.findStore.recentQueries,
            onRememberQuery: { split.findStore.rememberQuery($0) },
            onClearRecentQueries: { split.findStore.clearRecentQueries() },
            text: text,
            editor: { system },
            initialAnchor: 0,
            onMatchesChanged: { reveal, navigationToken in
                split.applyFindHighlights(
                    findModel,
                    reveal: reveal,
                    navigationToken: navigationToken,
                    navigationCoordinator: coordinator
                )
                published.continuation.yield(())
            },
            onNavigationIntent: { coordinator.folderSearchNavigationDidChange() },
            onClose: { split.closeFindBar(findModel) },
            onReplace: { _ in },
            onSelectAll: { _ in }
        )
        return (findBar, published.stream)
    }

    /// The tab's cached Find model, activated with `query` and with its
    /// matches computed against `text`.
    private static func activeFindModel(
        in findStore: EditorFindModelStore,
        identity: String,
        query: String,
        text: String
    ) async -> EditorFindModel {
        let findModel = findStore.model(for: identity)
        findModel.query = query
        findModel.isActive = true
        #expect(await findModel.updateMatches(in: text, preferringLocationNear: 0))
        return findModel
    }
}

extension DocumentEditorFindNavigationTests {
    @Test func staleFindCompletionCannotMoveNewerFolderSearchSelection() async throws {
        let coordinator = Self.makeCoordinator()
        let model = coordinator.makeWindowModel()
        let text = "old result\nnew result"
        model.tabStore.newTab(document: FileDocument(text: text))
        let tab = try #require(model.tabStore.activeTab)
        let identity = tab.id.uuidString
        let editorStore = EditorTextSystemStore()
        let findStore = EditorFindModelStore()
        let split = Self.makeSplit(model: model, tab: tab, text: text, editorStore: editorStore, findStore: findStore)
        let (_, window) = Self.mountInWindow(AnyView(
            EditorView(
                text: .constant(text),
                identity: identity,
                configuration: .default,
                store: editorStore
            )
        ))
        defer { window.contentView = nil; window.close() }

        let staleModel = EditorFindModel(query: "old")
        staleModel.isActive = true
        #expect(await staleModel.updateMatches(in: text))
        let staleToken = coordinator.folderSearchNavigationDidChange()

        let currentModel = EditorFindModel(query: "new")
        currentModel.isActive = true
        #expect(await currentModel.updateMatches(in: text))
        let currentToken = coordinator.folderSearchNavigationDidChange()

        let system = try #require(editorStore.existingSystem(for: identity))
        #expect(system.textView.window === window)
        #expect(!system.isDetachedFromEditorView)
        split.applyFindHighlights(
            currentModel,
            navigationToken: currentToken,
            navigationCoordinator: coordinator
        )
        let selectedByCurrent = system.selectedRange
        #expect(selectedByCurrent == NSRange(location: 11, length: 3))
        #expect(system.textView.window === window)
        #expect(!system.isDetachedFromEditorView)
        split.applyFindHighlights(
            staleModel,
            navigationToken: staleToken,
            navigationCoordinator: coordinator
        )
        #expect(system.selectedRange == selectedByCurrent)
    }
}

extension DocumentEditorFindNavigationTests {
    @Test func delayedAndMarkedFindResultsCannotConsumeFreshNavigation() async throws {
        let coordinator = Self.makeCoordinator()
        let model = coordinator.makeWindowModel()
        let text = "old old"
        model.tabStore.newTab(document: FileDocument(text: text))
        let tab = try #require(model.tabStore.activeTab)
        let identity = tab.id.uuidString
        let editors = EditorTextSystemStore()
        let store = EditorFindModelStore()
        let split = Self.makeSplit(model: model, tab: tab, text: text, editorStore: editors, findStore: store)
        let (_, window) = Self.mountInWindow(AnyView(EditorView(
            text: .constant(text), identity: identity, configuration: .default, store: editors
        )))
        defer { window.contentView = nil; window.close() }
        let system = try #require(editors.existingSystem(for: identity))
        let find = await Self.activeFindModel(in: store, identity: identity, query: "old", text: text)
        let (bar, signals) = Self.makeFindBar(
            findModel: find,
            text: text,
            system: system,
            split: split,
            coordinator: coordinator
        )
        let token = coordinator.folderSearchNavigationDidChange()
        let request = find.beginSearch(in: text)
        bar.navigate(find.findNext)
        #expect(find.currentIndex == 0)
        #expect(coordinator.folderSearchNavigationIsCurrent(token))
        #expect(await request.value)

        bar.recomputeMatches(anchor: 0, navigationToken: token)
        system.selectedRange = NSRange(location: 5, length: 0)
        #expect(await Self.waitForSignal(signals))
        #expect(system.selectedRange == NSRange(location: 5, length: 0))
        #expect(coordinator.folderSearchNavigationIsCurrent(token))

        system.setText("old! old")
        let afterReplacement = find.beginSearch(in: system.text, preferringLocationNear: 4)
        bar.refreshAfterTextChange()
        #expect(await afterReplacement.value)
        #expect(find.currentMatch?.range.location == 5)
        #expect(find.currentIndex == 1)
        _ = find.findPrevious()
        system.setText("new new!")
        let caret = NSRange(location: 7, length: 0)
        system.selectedRange = caret
        split.applyFindHighlights(find, navigationToken: token, navigationCoordinator: coordinator)
        #expect(system.selectedRange == caret)
        bar.navigate(find.findNext)
        #expect(find.currentIndex == 0)
        #expect(coordinator.folderSearchNavigationIsCurrent(token))

        try await Self.verifyMarkedFind(find, system: system, bar: bar, split: split, coordinator: coordinator)
    }

    private static func verifyMarkedFind(
        _ find: EditorFindModel,
        system: EditorTextSystem,
        bar: FindBarView,
        split: DocumentEditorSplitView,
        coordinator: WindowCoordinator
    ) async throws {
        let token = coordinator.folderSearchNavigationDidChange()
        let stale = try #require(find.replaceAllTransaction(with: "wrong"))
        system.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0),
                                      replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(system.textView.hasMarkedText())
        let composing = system.selectedRange
        let generation = find.searchGeneration
        split.applyFindReplacement(stale, model: find)
        #expect(find.searchGeneration == generation)
        #expect(!find.isSearching)
        find.query = "new"
        #expect(await find.updateMatches(in: system.text))
        bar.navigate(find.findNext)
        split.applyFindHighlights(find, navigationToken: token, navigationCoordinator: coordinator)
        try split.applySelectAllMatches(#require(find.selectionSetForAllMatches), navigationCoordinator: coordinator)
        #expect(system.textView.hasMarkedText())
        #expect(system.selectedRange == composing)
        #expect(coordinator.folderSearchNavigationIsCurrent(token))
        coordinator.toggleFind(find, in: system)
        #expect(!find.isActive)
        coordinator.toggleFind(find, in: system)
        #expect(!find.isActive)
        #expect(find.pendingRevealNavigationToken == nil)
        #expect(system.textView.hasMarkedText())
    }

    @Test func cachedFindBarRemountRefreshDoesNotRevealOverNewerSelection() async throws {
        let coordinator = Self.makeCoordinator()
        let model = coordinator.makeWindowModel()
        let text = "old result\nnew result"
        model.tabStore.newTab(document: FileDocument(text: text))
        let tab = try #require(model.tabStore.activeTab)
        let identity = tab.id.uuidString
        let editorStore = EditorTextSystemStore()
        let findStore = EditorFindModelStore()
        let findModel = await Self.activeFindModel(in: findStore, identity: identity, query: "old", text: text)
        // Capture the activation revision before the view remount. This is
        // the token `WindowCoordinator.toggleFind()` now stores; the later
        // folder navigation must make it stale without a delayed onAppear
        // callback minting a replacement intent.
        let activationToken = coordinator.folderSearchNavigationDidChange()
        findModel.pendingRevealNavigationToken = activationToken

        let split = Self.makeSplit(model: model, tab: tab, text: text, editorStore: editorStore, findStore: findStore)
        let editor = EditorView(
            text: .constant(text),
            identity: identity,
            configuration: .default,
            store: editorStore
        )
        let (hosting, window) = Self.mountInWindow(AnyView(editor))
        defer { window.contentView = nil; window.close() }

        let system = try #require(editorStore.existingSystem(for: identity))
        #expect(system.textView.window === window)
        let newerFolderSelection = NSRange(location: 11, length: 3)
        coordinator.folderSearchNavigationDidChange()
        system.revealSelection(utf16Range: newerFolderSelection, flash: false)
        let (findBar, published) = Self.makeFindBar(
            findModel: findModel,
            text: text,
            system: system,
            split: split,
            coordinator: coordinator
        )
        let callbackObserved = Task {
            await Self.waitForSignal(published)
        }
        hosting.rootView = AnyView(
            VStack(spacing: 0) {
                findBar.environment(\.windowCoordinator, coordinator)
                editor
            }
        )
        hosting.layoutSubtreeIfNeeded()
        #expect(await callbackObserved.value)

        let currentSystem = try #require(editorStore.existingSystem(for: identity))
        #expect(currentSystem === system)
        #expect(currentSystem.textView.window === window)
        #expect(!currentSystem.isDetachedFromEditorView)
        #expect(currentSystem.selectedRange == newerFolderSelection)
        #expect(findModel.pendingRevealNavigationToken == nil)
    }
}

extension DocumentEditorFindNavigationTests {
    @Test func cancelledCompositionKeepsCurrentUnscopedHighlightsWithoutMovingCaret() async throws {
        let coordinator = Self.makeCoordinator()
        let model = coordinator.makeWindowModel()
        let text = "cat cat"
        model.tabStore.newTab(document: FileDocument(text: text))
        let tab = try #require(model.tabStore.activeTab)
        let identity = tab.id.uuidString
        let editorStore = EditorTextSystemStore()
        let store = EditorFindModelStore()
        var live = text
        let split = Self.makeSplit(
            model: model, tab: tab, text: text, editorStore: editorStore, findStore: store,
            binding: Binding(get: { live }, set: { live = $0 })
        )
        let find = await Self.activeFindModel(in: store, identity: identity, query: "cat", text: text)
        _ = editorStore.system(for: identity, initialText: text, configuration: .default)
        let (_, window) = Self.mountInWindow(AnyView(split.editorPane))
        defer { window.contentView = nil; window.close() }
        let system = try #require(editorStore.existingSystem(for: identity))
        let view = try #require(system.textView as? EditorTextView)
        for _ in 0 ..< 100 where system.textChangeObserver == nil || find.isSearching {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(system.textChangeObserver != nil)
        let caret = NSRange(location: 7, length: 0)
        window.makeFirstResponder(view)
        system.selectedRange = caret
        split.applyFindHighlights(find, reveal: false)
        try #require(view.findMatches.count == 2)
        let index = find.currentIndex
        let marked = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: marked)
        try #require(view.hasMarkedText())
        view.setMarkedText("", selectedRange: .init(location: 0, length: 0), replacementRange: marked)
        try #require(!view.hasMarkedText())
        #expect(system.text == text)
        #expect(system.selectedRange == caret)
        #expect(find.matches.count == 2)
        #expect(view.findMatches == find.matches)
        #expect(view.currentFindMatchIndex == index)
        // A real change to those bytes must still invalidate the ranges immediately.
        system.selectedRange = .init(location: 0, length: 3)
        view.setMarkedText("dog", selectedRange: .init(location: 3, length: 0), replacementRange: marked)
        view.unmarkText()
        #expect(system.text == "dog cat")
        #expect(live == "dog cat")
        #expect(view.findMatches.isEmpty)
    }
}
