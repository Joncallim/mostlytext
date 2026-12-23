import AppKit
import AppSettings
import EditorCore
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

/// #183 F05 — a same-tab Save As that moves a document into a format with a
/// parser (unchanged text) must start that format's initial analysis.
@MainActor
@Suite("Format change starts analysis (#183 F05)")
struct FormatChangeAnalysisMountTests {
    @MainActor
    private struct Harness {
        let hosting: NSHostingView<AnyView>
        let window: NSWindow
        let parseStore: MarkdownParseStore
        let jsonStore: JSONAnalysisStore
        let identity: String
        let model: WorkspaceModel
        let text: String
        let outline = OutlineController()
    }

    private func makeView(
        _ harness: Harness,
        coordinator: WindowCoordinator
    ) throws -> AnyView {
        let tab = try #require(harness.model.tabStore.activeTab)
        let document = tab.document
        let stores = (
            EditorTextSystemStore(),
            EditorFindModelStore(),
            SyntaxHighlightStore(registry: GrammarRegistry())
        )
        return AnyView(
            DocumentEditorSplitView(
                model: harness.model,
                document: document,
                tab: tab,
                identity: harness.identity,
                text: .constant(harness.text),
                editorStore: stores.0,
                findStore: stores.1,
                highlightStore: stores.2,
                parseStore: harness.parseStore,
                jsonAnalysisStore: harness.jsonStore,
                themeController: ThemeController(),
                scrollController: ScrollSyncController(),
                outlineController: harness.outline
            )
            .environment(\.windowCoordinator, coordinator)
        )
    }

    private func pump(until condition: () -> Bool, timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private func withDocument(
        _ suffix: String, engine: any ParseExecuting = ParseEngine(),
        run: (Harness, WindowCoordinator, URL) async throws -> Void
    ) async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let model = coordinator.makeWindowModel()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("format-change." + suffix)
        let text = #"{"a": 1}"#
        try Data(text.utf8).write(to: url)
        let document = try FileDocument(fileURL: url, recoveryBuffer: coordinator.recoveryBuffer).load()
        model.tabStore.newTab(document: document)
        let tab = try #require(model.tabStore.activeTab)
        let harness = Harness(
            hosting: NSHostingView(rootView: AnyView(EmptyView())),
            window: NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            ),
            parseStore: MarkdownParseStore(engine: engine, debounce: .milliseconds(1)),
            jsonStore: JSONAnalysisStore(debounce: .milliseconds(1)),
            identity: tab.id.uuidString,
            model: model,
            text: text
        )
        harness.window
            .animationBehavior = .none // headless tests: window transition animations leak blocked dispatch workers
        harness.window.contentView = harness.hosting
        harness.window.makeKeyAndOrderFront(nil)
        defer { harness.window.orderOut(nil) }

        harness.hosting.rootView = try makeView(harness, coordinator: coordinator)
        harness.hosting.layoutSubtreeIfNeeded()
        try await run(harness, coordinator, root.appendingPathComponent("saved.json"))
    }

    private func saveAsJSON(_ harness: Harness, _ coordinator: WindowCoordinator, _ destination: URL) async throws {
        let before = try #require(harness.model.activeDocument)
        await harness.model.saveAs(to: destination, expecting: before)
        try #require(harness.model.activeDocument?.format.id == "json")
        try #require(harness.model.tabStore.activeTabID?.uuidString == harness.identity)
        try #require(try Data(contentsOf: destination) == Data(harness.text.utf8))
        harness.hosting.rootView = try makeView(harness, coordinator: coordinator)
        harness.hosting.layoutSubtreeIfNeeded()
        await pump { !harness.outline.jsonItems.isEmpty }
        try #require(!harness.outline.jsonItems.isEmpty)
        #expect(harness.jsonStore.existingSession(for: harness.identity)?.result?.isValid == true)
    }

    @Test func movingUnchangedTextIntoJSONStartsJSONAnalysis() async throws {
        try await withDocument("txt") { harness, coordinator, target in
            await pump(until: { false }, timeout: 0.5)
            #expect(harness.jsonStore.existingSession(for: harness.identity)?.result == nil)
            try await saveAsJSON(harness, coordinator, target)
        }
    }

    private struct HeldMarkdown: ParseExecuting {
        let gate: FolderSearchGate

        func parse(_ text: String, options: MarkdownParseOptions, revision: Int) async throws -> MarkdownDocument {
            let result = try await ParseEngine().parse(text, options: options, revision: revision)
            // Task cancellation must not substitute for safe completion handling.
            await Task.detached { await gate.wait() }.value
            return result
        }
    }

    @Test func pendingMarkdownParseRetiresTheOldFormatMessage() async throws {
        let gate = FolderSearchGate()
        defer { gate.release() }
        try await withDocument("txt", engine: HeldMarkdown(gate: gate)) { harness, coordinator, target in
            let original = try #require(harness.model.activeDocument)
            let outline = harness.outline
            await pump { outline.markdownRebuildCount > 0 }
            let name = original.format.displayName(locale: .current)
            try #require(outline.availability == .unsupportedFormat(formatName: name))

            let markdown = target.deletingPathExtension().appendingPathExtension("md")
            await harness.model.saveAs(to: markdown, expecting: original)
            try #require(harness.model.activeDocument?.format.id == "markdown")
            try #require(harness.model.tabStore.activeTabID?.uuidString == harness.identity)
            harness.hosting.rootView = try makeView(harness, coordinator: coordinator)
            harness.hosting.layoutSubtreeIfNeeded()
            try #require(await FolderSearchGate.waitForEntry(gate.entered))
            #expect(outline.availability == .notParsed)
            #expect(outline.items.isEmpty)
            gate.release()
            await pump { outline.availability == .noHeadings }
            #expect(outline.availability == .noHeadings)
            #expect(try Data(contentsOf: markdown) == Data(harness.text.utf8))
        }
    }

    @Test func lateMarkdownCompletionCannotClearTheNewJSONOutline() async throws {
        let gate = FolderSearchGate()
        defer { gate.release() }
        try await withDocument("md", engine: HeldMarkdown(gate: gate)) { harness, coordinator, target in
            try #require(await FolderSearchGate.waitForEntry(gate.entered))
            let session = try #require(harness.parseStore.existingSession(for: harness.identity))
            try #require(session.isParsing)
            try await saveAsJSON(harness, coordinator, target)
            let revision = harness.outline.jsonRebuildCount
            gate.release()
            await pump { !session.isParsing }
            try #require(!session.isParsing)
            #expect(harness.outline.jsonRebuildCount == revision)
            #expect(!harness.outline.jsonItems.isEmpty)
            harness.outline.activateJSON("$.a")
            #expect(harness.outline.pendingJSONJumpSourceRange == 6 ..< 7)
        }
    }
}
