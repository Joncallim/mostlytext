import AppKit
import EditorCore
import FileCore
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
    func waitFor(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(condition(), sourceLocation: sourceLocation)
    }

    func sendReturn(to window: NSWindow, keyCode: UInt16 = 36) throws {
        let key = keyCode == 76 ? "\u{3}" : "\r"
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: keyCode == 76 ? .numericPad : [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode
        ))
        window.sendEvent(event)
    }

    /// The native field editor can commit a pending character and deliver
    /// an action to the same field during a single Return. Exercise both
    /// events through the real window, not a direct model invocation.
    func confirmFieldInput(_ value: String, in window: NSWindow, keyCode: UInt16 = 36) async throws {
        let field = try #require(window.firstResponder as? NSTextView)
        try #require(field.isFieldEditor)
        field.setMarkedText(value, selectedRange: NSRange(location: value.utf16.count, length: 0),
                            replacementRange: NSRange(location: 0, length: field.string.utf16.count))
        try #require(field.hasMarkedText())
        try sendReturn(to: window, keyCode: keyCode)
        try await waitFor { !field.hasMarkedText() }
        #expect(field.string == value)
        #expect(window.firstResponder === field)
    }

    func withEditor(
        _ name: String, text: String,
        run: @MainActor (WindowCoordinator, WindowController, EditorTextSystem, String, URL) async throws -> Void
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

    @Test func textDocumentExplainsTheMissingOutlineWithoutParsingCommentsAsHeadings() async throws {
        let source = "# A comment\r\ncafé\r\n"
        try await withEditor("example.txt", text: source) { _, owner, system, key, _ in
            let outline = owner.outlineController
            try await waitFor { outline.markdownRebuildCount > 0 }
            let format = try #require(owner.model.activeDocument?.format)
            #expect(outline.availability == .unsupportedFormat(formatName: format.displayName(locale: .current)))
            #expect(outline.items.isEmpty)
            #expect(outline.currentItemID == nil)
            #expect(outline.jsonAvailability == .notParsed)
            let parser = owner.parseStore.session(for: key)
            #expect(!parser.isParsing)
            #expect(parser.document == nil)
            #expect(owner.model.activeDocument?.text.utf8.elementsEqual(source.utf8) == true)
            #expect(system.text.utf8.elementsEqual(source.utf8))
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

    @Test(arguments: ["md", "json"], [false, true])
    func previewOnlyOutlineSelectsOnlyAnExactRetainedSource(format: String, stale: Bool) async throws {
        let json = format == "json"
        let source = json ? #"{"k":"Å","other":1}"# : "# Å\n\n# Destination"
        try await withEditor("retained." + format, text: source) { _, owner, system, _, _ in
            let outline = owner.outlineController
            let id = try #require(owner.model.tabStore.activeTabID)
            owner.model.tabStore.setPreviewLayout(.previewOnly, for: id)
            try await waitFor {
                (json ? !outline.jsonItems.isEmpty : outline.items.count == 2)
                    && system.isDetachedFromEditorView && system.textView.window == nil
            }
            let hidden = stale ? source.replacingOccurrences(of: "Å", with: "Å") : source
            if stale {
                system.setText(hidden)
                try #require(source == system.text && !source.isExactlyEqual(to: system.text))
            }
            let initial = EditorSelectionSet(single: NSRange(location: 0, length: 0))
            system.selectionSet = initial
            let responder = owner.window?.firstResponder
            if json {
                outline.activateJSON("$.other")
                try #require(outline.pendingJSONJumpSourceRange != nil)
                try await waitFor { outline.pendingJSONJumpSourceRange == nil }
            } else {
                outline.activate(1)
                try #require(outline.pendingJumpLineRange != nil)
                try await waitFor { outline.pendingJumpLineRange == nil }
            }
            let heading = (source as NSString).range(of: json ? "1" : "# Destination", options: .literal)
            #expect(system.selectionSet == (stale ? initial : EditorSelectionSet(single: heading)))
            #expect(system.isDetachedFromEditorView && system.textView.window == nil)
            #expect(owner.window?.firstResponder === responder)
            #expect(system.text.isExactlyEqual(to: hidden))
            #expect(owner.model.activeDocument?.text.isExactlyEqual(to: source) == true)
            if !stale {
                owner.model.tabStore.setPreviewLayout(.defaultMode, for: id)
                try await waitFor { system.canApplyCommandEdit && system.textView.window === owner.window }
                #expect(system.selectionSet == EditorSelectionSet(single: heading))
                #expect(system.text.isExactlyEqual(to: source))
            }
        }
    }

    @Test func previewOnlyCannotFormatJSONOrClearTheEditorsFindScope() async throws {
        let source = #"{"a":"cat","b":"cat"}"#
        try await withEditor("scope.json", text: source) { coordinator, owner, system, key, _ in
            let id = try #require(owner.model.tabStore.activeTabID)
            let window = try #require(owner.window)
            try await waitFor { window.isKeyWindow && coordinator.canPerformJSONFormatting }
            let find = owner.findStore.model(for: key)
            let selection = (source as NSString).range(of: "cat", options: .backwards)
            system.selectionSet = EditorSelectionSet(single: selection)
            find.options.searchesSelectionOnly = true
            coordinator.toggleFind()
            try await waitFor { find.isActive && find.searchDomain == selection && find.matches.count == 1 }
            owner.model.tabStore.setPreviewLayout(.previewOnly, for: id)
            try await waitFor { system.isDetachedFromEditorView && system.textView.window == nil }
            try #require(find.isActive && find.searchDomain == selection && window.isKeyWindow)
            #expect(coordinator.keyEditorController == nil)
            #expect(!coordinator.canPerformJSONFormatting)
            coordinator.performJSONFormatting(sortKeys: true)
            coordinator.toggleFind()
            #expect(find.isActive)
            #expect(find.searchDomain == selection)
            #expect(find.matches.map(\.range) == [selection])
            owner.model.tabStore.setPreviewLayout(.defaultMode, for: id)
            try await waitFor { system.canApplyCommandEdit && system.textView.window === window }
            #expect(coordinator.keyEditorController === owner)
            #expect(coordinator.canPerformJSONFormatting)
            #expect(find.isActive && find.searchDomain == selection)
            #expect(find.matches.map(\.range) == [selection])
            #expect(system.text.isExactlyEqual(to: source))
            #expect(owner.model.activeDocument?.text.isExactlyEqual(to: source) == true)
            coordinator.toggleFind()
            #expect(!find.isActive)
        }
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
    /// On a 1,024-point display the whole sidebar fits before x = 148.
    /// Match the table beside the editor, never the JSON preview table.
    private func visibleSidebar(in view: NSView?, before edge: CGFloat) -> NSTableView? {
        guard let view, !view.isHiddenOrHasHiddenAncestor, !view.visibleRect.isEmpty else { return nil }
        if let table = view as? NSTableView, table.numberOfRows > 0 {
            let frame = table.convert(table.visibleRect, to: nil)
            if frame.minX >= 0, frame.maxX <= edge + 1 {
                return table
            }
        }
        for child in view.subviews {
            if let sidebar = visibleSidebar(in: child, before: edge) {
                return sidebar
            }
        }
        return nil
    }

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
            @MainActor func leftEdge() -> CGFloat {
                editor.convert(editor.visibleRect, to: nil).minX
            }
            try await waitFor { visibleSidebar(in: window.contentView, before: leftEdge()) != nil }
            let visible = leftEdge()
            try #require(window.makeFirstResponder(editor))
            window.makeKey()
            try #require(window.isKeyWindow)
            // The visible-list control must not require a second shortcut.
            coordinator.focusOutline(in: owner)
            try await waitFor { window.firstResponder is NSTableView }
            let mounted = try #require(window.firstResponder as? NSTableView)
            try #require(mounted === visibleSidebar(in: window.contentView, before: leftEdge()))
            let sidebarWidth = mounted.visibleRect.width
            try #require(sidebarWidth > 0)
            try #require(window.makeFirstResponder(editor))
            owner.model.sidebarVisible = false
            // During the split animation the editor expands before the table
            // has really been hidden. A request then tests a visible list.
            try await waitFor {
                leftEdge() <= visible - sidebarWidth + 1 &&
                    (mounted.window == nil || mounted.isHiddenOrHasHiddenAncestor || mounted.visibleRect.isEmpty)
            }
            try #require(window.firstResponder === editor)
            let original = system.selectedRange
            coordinator.focusOutline(in: owner)
            try await waitFor { leftEdge() >= visible - 1 }
            try await waitFor { window.firstResponder is NSTableView }
            let table = try #require(window.firstResponder as? NSTableView)
            #expect(table === visibleSidebar(in: window.contentView, before: leftEdge()))
            #expect(table.window === window)
            #expect(!table.isHiddenOrHasHiddenAncestor)
            #expect(table.selectedRow >= 0)
            #expect(system.text == source)
            #expect(system.selectedRange == original)
        }
    }

    @Test func pendingListFocusDoesNotSurviveADifferentDestination() async throws {
        try await withEditor("target.md", text: "# One\n") { coordinator, owner, system, _, _ in
            let window = try #require(owner.window)
            window.makeKey()
            try #require(window.isKeyWindow)
            let focus = owner.outlineListFocus
            let editor = system.textView
            try #require(window.makeFirstResponder(editor))
            @MainActor func request() throws -> UUID {
                coordinator.focusOutline(in: owner)
                return try #require(focus.pending)
            }

            let first = try request()
            let second = try request()
            #expect(!focus.take(first, in: owner, window: window))
            #expect(focus.take(second, in: owner, window: window))
            #expect(!focus.take(second, in: owner, window: window))
            let changed = try request()
            try #require(window.makeFirstResponder(nil))
            #expect(!focus.take(changed, in: owner, window: window))
            try #require(window.makeFirstResponder(editor))
            let hidden = try request()
            owner.model.sidebarVisible = false
            #expect(!focus.take(hidden, in: owner, window: window))

            let inactive = try request()
            owner.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: window))
            #expect(!focus.take(inactive, in: owner, window: window))

            let switched = try request()
            owner.model.tabStore.newTab(document: FileDocument(text: "different"))
            #expect(!focus.take(switched, in: owner, window: window))
            #expect(system.text == "# One\n")
        }
    }

    @Test func composingAfterARequestKeepsTheEditorAsFirstResponder() async throws {
        let text = "# One\n"
        try await withEditor("compose.md", text: text) { coordinator, owner, system, _, _ in
            let window = try #require(owner.window)
            window.makeKey()
            let editor = system.textView
            try #require(window.isKeyWindow && window.makeFirstResponder(editor))
            coordinator.focusOutline(in: owner)
            let id = try #require(owner.outlineListFocus.pending)
            let marked = (text as NSString).range(of: "One")
            editor.setMarkedText("One", selectedRange: NSRange(location: 1, length: 0), replacementRange: marked)
            defer { editor.unmarkText() }
            try #require(editor.hasMarkedText())
            #expect(!owner.outlineListFocus.take(id, in: owner, window: window))
            #expect(editor.markedRange() == marked)
            #expect(system.text == text)
        }
    }
}
