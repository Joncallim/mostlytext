import AppKit
import EditorCore
import Foundation
import JSONSupport
@testable import MacDown2
import MarkdownEngine
import OutlineUI
import Testing
import Workspace

@MainActor
@Suite("Outline actions in the mounted workspace")
struct OutlineActionOwnershipTests {
    private func waitFor(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition(), sourceLocation: sourceLocation)
    }

    private func withEditor(
        _ name: String, text: String,
        run: (WindowCoordinator, WindowController, EditorTextSystem, String, URL) async throws -> Void
    ) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        defer {
            coordinator.controllers.forEach { $0.close() }
            try? FileManager.default.removeItem(at: root)
        }
        let url = root.appendingPathComponent(name)
        let sibling = root.appendingPathComponent("other.md")
        try Data(text.utf8).write(to: url)
        try Data("other".utf8).write(to: sibling)
        await coordinator.openDocument(at: url, folderRoot: root, folderAccessURL: root)
        let owner = try #require(coordinator.controllerForDocument(url: url))
        let key = try #require(owner.model.tabStore.activeTabID?.uuidString)
        let system = try #require(owner.editorStore.existingSystem(for: key))
        let window = try #require(owner.window)
        window.animationBehavior = .none
        window.makeKeyAndOrderFront(nil)
        try await waitFor { system.textView.window === window && system.canApplyCommandEdit }
        try await run(coordinator, owner, system, key, sibling)
    }

    @Test(arguments: ["md", "json"])
    func focusOutlineRetiresAFileSelectionBeforeReturn(_ format: String) async throws {
        let json = format == "json"
        try await withEditor("note." + format,
                             text: json ? #"{"k":42}"# : "# One\n") { coordinator, owner, _, _, file in
            let outline = owner.outlineController
            try await waitFor { json ? !outline.jsonItems.isEmpty : !outline.items.isEmpty }
            owner.model.sidebarVisible = false
            owner.model.setSectionExpanded(.outline, false)
            owner.fileTreeModel.selectedURL = file
            coordinator.focusOutline(in: owner)
            #expect(owner.model.sidebarVisible)
            #expect(owner.model.isSectionExpanded(.outline))
            #expect(owner.fileTreeModel.selectedURL == nil)
            #expect(json ? outline.jsonSelectedItemID != nil : outline.selectedItemID != nil)
        }
    }

    @Test func equalWidthCanonicalJSONEditRefreshesTheDisplayedAnalysis() async throws {
        let initial = #"{"k":"Å","other":1}"#
        let edited = #"{"k":"Å","other":1}"#
        try #require(initial == edited && initial.utf16.count == edited.utf16.count)
        try #require(!initial.utf8.elementsEqual(edited.utf8))
        try await withEditor("value.json", text: initial) { _, owner, system, key, _ in
            let session = owner.jsonAnalysisStore.session(for: key)
            let outline = owner.outlineController
            try await waitFor { !outline.jsonItems.isEmpty && !session.isAnalyzing }
            let revision = outline.jsonRebuildCount
            let generation = session.completedAnalysisCount
            system.textView.insertText("Å", replacementRange: (initial as NSString).range(of: "Å"))
            try #require(system.text.utf8.elementsEqual(edited.utf8))
            try await waitFor { owner.model.activeDocument?.text.utf8.elementsEqual(edited.utf8) == true }
            try await waitFor { session.completedAnalysisCount > generation && !session.isAnalyzing }
            try #require(session.result?.text.utf8.elementsEqual(edited.utf8) == true)
            try await waitFor { outline.jsonRebuildCount > revision }
            outline.activateJSON("$.other")
            try await waitFor { outline.pendingJSONJumpSourceRange == nil }
            #expect(system.selectedRange == (edited as NSString).range(of: "1"))
        }
    }

    @Test func equalWidthAnalysisKeepsTheLatestSourceAndReachesOutlineObservers() async throws {
        let first = JSONAnalyzer.analyze(#"["Å"]"#)
        let second = JSONAnalyzer.analyze(#"["Å"]"#)
        try #require(first.text == second.text && !first.text.utf8.elementsEqual(second.text.utf8))
        #expect(first != second)
        let session = JSONAnalysisSession()
        _ = await session.analyzeNow(first.text)
        _ = await session.analyzeNow(second.text)
        #expect(session.completedAnalysisCount == 2)
        #expect(session.result?.text.utf8.elementsEqual(second.text.utf8) == true)
    }

    @Test func aClickDuringMarkdownDebounceNeverJumpsToUnrelatedText() async throws {
        let original = "# A\n\n# B\n"
        let prefix = "XYZ\n\n"
        try await withEditor("shift.md", text: original) { _, owner, system, key, _ in
            let outline = owner.outlineController
            let parser = owner.parseStore.session(for: key)
            try await waitFor { outline.items.count == 2 && !parser.isParsing }
            system.textView.insertText(prefix, replacementRange: NSRange(location: 0, length: 0))
            let expected = system.selectedRange
            try #require(system.text == prefix + original && parser.publishedText == original)
            outline.activate(1)
            try await waitFor { outline.pendingJumpLineRange == nil }
            #expect(system.selectedRange == expected)
            try await waitFor { outline.items.last?.lineRange.lowerBound == 5 }
            outline.activate(1)
            try await waitFor { outline.pendingJumpLineRange == nil }
            #expect(system.selectedRange.location == (system.text as NSString).range(of: "# B").location)
            #expect(system.text == prefix + original)
        }
    }

    @Test(arguments: ["md", "json"])
    func markedTextSurvivesOutlineNavigationEvenWhenBytesMatch(_ format: String) async throws {
        let json = format == "json"
        let text = json ? #"{"k":42}"# : "# A\n\n# B\n"
        try await withEditor("marked." + format, text: text) { _, owner, system, _, _ in
            let outline = owner.outlineController
            try await waitFor { json ? !outline.jsonItems.isEmpty : outline.items.count == 2 }
            let view = system.textView
            let marked = (text as NSString).range(of: json ? "k" : "A")
            view.setMarkedText(json ? "k" : "A", selectedRange: NSRange(location: 1, length: 0),
                               replacementRange: marked)
            defer { view.unmarkText() }
            let selection = system.selectedRange
            try #require(view.hasMarkedText() && system.text == text)
            if json {
                outline.activateJSON("$.k")
                try #require(outline.pendingJSONJumpSourceRange != nil)
                try await waitFor { outline.pendingJSONJumpSourceRange == nil }
            } else {
                outline.activate(1)
                try #require(outline.pendingJumpLineRange != nil)
                try await waitFor { outline.pendingJumpLineRange == nil }
            }
            #expect(view.markedRange() == marked)
            #expect(system.selectedRange == selection)
            #expect(system.text == text)
        }
    }
}

extension OutlineActionOwnershipTests {
    @Test(arguments: ["md", "json"])
    func revealingTheSidebarFocusesTheListInsteadOfLeavingReturnInTheEditor(_ format: String) async throws {
        let json = format == "json"
        let source = json ? #"{"k":42,"other":0}"# : "# One\n\n# Two\n"
        try await withEditor("focus." + format, text: source) { coordinator, owner, system, _, _ in
            let window = try #require(owner.window)
            let outline = owner.outlineController
            owner.model.sidebarVisible = true
            try await waitFor { json ? !outline.jsonItems.isEmpty : outline.items.count == 2 }
            let editor = system.textView
            @MainActor func leftEdge() -> CGFloat { editor.convert(editor.visibleRect, to: nil).minX }
            try await waitFor { leftEdge() > 150 }
            let visible = leftEdge()
            try #require(window.makeFirstResponder(editor))
            window.animationBehavior = .documentWindow
            // The visible-list control should never need a second shortcut.
            coordinator.focusOutline(in: owner)
            try await waitFor { window.firstResponder is NSTableView }
            let mounted = try #require(window.firstResponder as? NSTableView)
            try #require(window.makeFirstResponder(editor))
            owner.model.sidebarVisible = false
            // During the split animation the editor expands before the table
            // has really been hidden. A request then tests a visible list.
            try await waitFor {
                leftEdge() < visible - 100 &&
                    (mounted.window == nil || mounted.isHiddenOrHasHiddenAncestor || mounted.visibleRect.isEmpty)
            }
            try #require(window.firstResponder === editor)
            // Sample the settled hidden state, independently of the first
            // geometry change during the split animation.
            try await Task.sleep(for: .milliseconds(650))
            try #require(window.firstResponder === editor)
            let original = system.selectedRange
            coordinator.focusOutline(in: owner)
            try await waitFor { leftEdge() >= visible - 1 }
            try await Task.sleep(for: .milliseconds(650))
            try await waitFor { window.firstResponder is NSTableView }
            let table = try #require(window.firstResponder as? NSTableView)
            #expect(table.window === window)
            #expect(!table.isHiddenOrHasHiddenAncestor)
            #expect(table.selectedRow >= 0)
            #expect(system.text == source)
            #expect(system.selectedRange == original)
        }
    }
}
