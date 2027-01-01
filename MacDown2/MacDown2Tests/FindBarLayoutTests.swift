import AppKit
import ApplicationServices
import EditorCore
import FileCore
@testable import MacDown2
import SwiftUI
import Testing
import TextSearch
import Workspace

@MainActor
@Suite("Find controls in the editor pane", .serialized)
struct FindBarLayoutTests {
    private func bar() -> FindBarView {
        FindBarView(
            model: EditorFindModel(query: "leaf"), recentQueries: [],
            onRememberQuery: { _ in }, onClearRecentQueries: {}, text: "leaf", editor: { nil },
            initialAnchor: 0, onMatchesChanged: { _, _ in }, onNavigationIntent: { 0 },
            onClose: {}, onReplace: { _ in }, onSelectAll: { _ in }
        )
    }

    @Test func aSplitPaneCanDisplayTheWholeBar() {
        for language in ["en", "fr", "pl", "ja"] {
            let host = NSHostingController(rootView: bar().environment(\.locale, Locale(identifier: language)))
            let wide = host.sizeThatFits(in: CGSize(width: 940, height: 600))
            for width: CGFloat in [84, 120, 150, 280, 398] {
                let narrow = host.sizeThatFits(in: CGSize(width: width, height: 600))
                #expect(narrow.width <= width, "Find controls overflow in \(language)")
                #expect(narrow.height > wide.height, "Controls should wrap in \(language)")
            }
        }
    }

    @Test func resizingKeepsTheRequestedSplitWhenItFits() {
        for mode in [PreviewLayoutMode.editorOnly, .previewOnly] {
            #expect(DocumentSplit.displayed(mode, in: 144) == mode)
        }
        for requested in [0.15, 0.25, 0.5, 0.85] {
            let mode = PreviewLayoutMode.split(fraction: requested)
            for total: CGFloat in [144, 193, 250.5, 420, 1000] {
                let displayed = DocumentSplit.displayed(mode, in: total)
                let editor = PreviewPaneWidths.editorWidth(in: total, layout: displayed)
                let preview = PreviewPaneWidths.previewWidth(in: total, layout: displayed)
                let minimum = min((total - dividerWidth) / 2, 96)
                #expect(editor >= minimum - 0.001)
                #expect(preview >= minimum - 0.001)
                #expect(abs(editor + preview + dividerWidth - total) < 0.001)
            }
            #expect(DocumentSplit.displayed(mode, in: 1000) == mode)
        }
    }

    @Test func aDragAgainstTheLimitCannotChangeTheStoredSplit() {
        let left = PreviewLayoutMode.split(fraction: 0.15)
        let right = PreviewLayoutMode.split(fraction: 0.85)
        for requested in [left, right] {
            for travel: CGFloat in [-10, 0, 10] {
                #expect(DocumentSplit.dragged(requested, in: 193, by: travel) == requested)
            }
            let outward: CGFloat = requested == left ? -10 : 10
            for travel: CGFloat in [0, outward] {
                let result = DocumentSplit.dragged(requested, in: 420, by: travel)
                #expect(DocumentSplit.displayed(result, in: 1000) == requested)
            }
        }
        let moved = DocumentSplit.dragged(left, in: 420, by: 9)
        #expect(moved == .split(fraction: 0.25))
        #expect(DocumentSplit.dragged(.defaultMode, in: 1000, by: -100) == .split(fraction: 0.4))
    }

    @Test func aShortDocumentWindowReservesSpaceBelowFind() throws {
        typealias Harness = DocumentEditorFindNavigationTests
        let model = Harness.makeCoordinator().makeWindowModel()
        let source = "canary"
        model.tabStore.newTab(document: FileDocument(text: source, recoveryBuffer: .isolatedForTest()))
        let tab = try #require(model.tabStore.activeTab)
        let searches = EditorFindModelStore()
        let find = searches.model(for: tab.id.uuidString)
        find.query = source
        find.isActive = true
        let split = Harness.makeSplit(
            model: model, tab: tab, text: source, editorStore: EditorTextSystemStore(), findStore: searches
        )
        // Hosting can propose less height than the window's initial minimum.
        let host = NSHostingController(rootView: split)
        let actual = host.sizeThatFits(in: CGSize(width: 193, height: 96))
        #expect(actual.height >= 164)
    }

    @Test(arguments: [true, false], [CGFloat(144), 193])
    func theSmallestSplitKeepsBothTheQueryAndSourceInView(wrapping: Bool, width: CGFloat) async throws {
        typealias Harness = DocumentEditorFindNavigationTests
        let coordinator = Harness.makeCoordinator()
        let model = coordinator.makeWindowModel()
        let source = "final leaf"
        model.tabStore.newTab(document: FileDocument(text: source, recoveryBuffer: coordinator.recoveryBuffer))
        let id = try #require(model.tabStore.activeTabID)
        model.tabStore.setPreviewLayout(.split(fraction: 0.15), for: id)
        let tab = try #require(model.tabStore.activeTab)
        let systems = EditorTextSystemStore()
        let searches = EditorFindModelStore()
        let find = searches.model(for: id.uuidString)
        find.query = "leaf"
        find.isActive = true
        let split = Harness.makeSplit(
            model: model, tab: tab, text: source, editorStore: systems, findStore: searches
        )
        // Exercise the minimum document width and a narrower host proposal.
        coordinator.appSettings.editor.wrapsLines = wrapping
        let (host, window) = Harness.mountInWindow(AnyView(
            split.environment(\.windowCoordinator, coordinator)
                .environment(\.locale, Locale(identifier: "fr"))
                .environment(\.appSettings, coordinator.appSettings)
                .frame(width: width, height: 164)
        ))
        defer { window.contentView = nil; window.close() }
        let editor = try #require(systems.existingSystem(for: id.uuidString))
        let scrollView = try #require(editor.textView.enclosingScrollView)
        let query = try #require(field(in: host, matching: find.query))
        try #require(scrollView.hasHorizontalScroller == !wrapping)
        #expect(query.visibleRect.width >= 64)
        #expect(query.visibleRect.height >= 16)
        #expect(scrollView.contentView.bounds.height >= 22)
        #expect(scrollView.contentView.visibleRect.height >= 48)
        let roomForText = scrollView.contentView.visibleRect.width - 2 * editor.textView.textContainerInset.width
        #expect(roomForText >= 16)
        #expect(model.tabStore.activeTab?.previewLayout == .split(fraction: 0.15))
        #expect(editor.text == source)
        try await OutlineActionOwnershipTests().waitFor { editor.textView.accessibilityLabel() != nil }
        #expect(editor.textView.accessibilityLabel() == "Éditeur")
    }

    @Test func changingFolderSearchWidthPreservesTheFieldEditorAndMarkedText() async throws {
        let model = FolderSearchModel(index: WorkspaceFileIndex())
        model.query = "map"
        let view = FolderSearchView(model: model, reviewWindow: { nil }, onOpen: { _, _ in })
        let (host, window) = DocumentEditorFindNavigationTests.mountInWindow(AnyView(
            VStack { view }.environment(\.locale, Locale(identifier: "pl"))
        ))
        defer { window.contentView = nil; window.close() }
        let query = try #require(field(in: host, matching: "map"))
        func awaitPrompt(_ prompt: String, compact: Bool) async throws {
            // The geometry callback updates state after layout. Observe the
            // actual placeholder before inspecting the same field editor.
            for _ in 0 ..< 100 {
                if query.placeholderString == prompt, (query.visibleRect.width < 140) == compact {
                    break
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(query.placeholderString == prompt)
            try #require((query.visibleRect.width < 140) == compact)
        }
        let fullPrompt = "Szukaj w folderze…"
        try await awaitPrompt(fullPrompt, compact: false)
        try #require(window.makeFirstResponder(query))
        let editor = try #require(query.currentEditor() as? NSTextView)
        editor.setMarkedText("地図", selectedRange: NSRange(location: 1, length: 0),
                             replacementRange: NSRange(location: 1, length: 1))
        try #require(editor.hasMarkedText())
        let selection = editor.selectedRange()
        let marked = editor.markedRange()
        let text = editor.string

        for width: CGFloat in [116, 430] {
            window.setContentSize(NSSize(width: width, height: 300))
            host.layoutSubtreeIfNeeded()
            try await awaitPrompt(width < 140 ? "Szukaj" : fullPrompt, compact: width < 140)
            #expect(query.visibleRect.width >= 64)
            #expect(window.firstResponder === editor)
            #expect(query.currentEditor() === editor)
            #expect(editor.hasMarkedText())
            #expect(editor.markedRange() == marked)
            #expect(editor.selectedRange() == selection)
            #expect(editor.string.utf8.elementsEqual(text.utf8))
        }
    }

    private func field(in view: NSView, matching value: String) -> NSTextField? {
        if let candidate = view as? NSTextField, candidate.isEditable, candidate.stringValue == value {
            return candidate
        }
        for child in view.subviews {
            if let match = field(in: child, matching: value) {
                return match
            }
        }
        return nil
    }
}

extension FindBarLayoutTests {
    @Test(arguments: [false, true])
    func returnInReplacePreservesThePreviousEditAndBothUndoSteps(composing: Bool) async throws {
        let harness = OutlineActionOwnershipTests()
        let source = "# Other\n"
        try await harness.withEditor("note.md", text: source) { coordinator, owner, editor, id, _ in
            let window = try #require(owner.window)
            try await harness.waitFor { window.isKeyWindow && editor.textView.visibleRect.height > 0 }
            try #require(window.makeFirstResponder(editor.textView))
            editor.selectedRange = NSRange(location: source.utf16.count, length: 0)
            editor.textView.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
            let history = editor.undoManager
            try await harness.waitFor { history.groupingLevel == 0 && history.canUndo }
            try #require(owner.model.activeDocument?.text == source + "b")
            editor.selectedRange = NSRange(location: 2, length: 5)
            let find = owner.findStore.model(for: id)
            let initial = composing ? "Old" : "New"
            find.replacementText = initial
            coordinator.toggleFind()
            let root = try #require(window.contentView)
            try await harness.waitFor {
                find.isActive && find.matchCount == 1 && !find.isSearching &&
                    field(in: root, matching: initial) != nil
            }
            let replacement = try #require(field(in: root, matching: initial))
            try #require(window.makeFirstResponder(replacement))
            try await harness.waitFor { replacement.currentEditor() === window.firstResponder }
            if composing {
                try await harness.confirmFieldInput("New", in: window)
                try #require(editor.text == source + "b")
                #expect(editor.selectedRange == NSRange(location: 2, length: 5))
            }
            try harness.sendReturn(to: window)
            try await harness.waitFor { history.groupingLevel == 0 && !find.isSearching }
            #expect(editor.text == "# New\nb")
            #expect(owner.model.activeDocument?.text == "# New\nb")
            try #require(history.canUndo)
            history.undo()
            #expect(editor.text == source + "b")
            #expect(owner.model.activeDocument?.text == source + "b")
            try #require(history.canUndo)
            history.undo()
            #expect(editor.text == source)
            #expect(owner.model.activeDocument?.text == source)
        }
    }

    @Test func findActionsAndPopulatedReplacementAnnounceTheirFrenchNames() async throws {
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        let control = bar()
        control.model.replacementText = "Orme"
        let view = control.environment(\.locale, Locale(identifier: "fr"))
        let (host, window) = DocumentEditorFindNavigationTests.mountInWindow(AnyView(view))
        defer { window.close() }
        window.title = UUID().uuidString
        host.display()
        let expected = [
            "findBarPreviousButton": "Rechercher le précédent",
            "findBarNextButton": "Rechercher le suivant",
            "findBarSelectAllButton": "Sélectionner toutes les correspondances",
            "findBarCloseButton": "Fermer (Échap)",
            "findBarReplaceField": "Remplacer",
        ]
        var names = [String: String]()
        try await OutlineActionOwnershipTests().waitFor {
            names = [:]
            for item in findControls(in: window.title) where expected[item.id] != nil {
                names[item.id] = item.label ?? item.title ?? ""
            }
            return names.count == expected.count
        }
        #expect(names == expected)
    }

    @Test func aFindOptionExposesItsFullNameAndState() async throws {
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        let name = "Regular Expression"
        let control = bar()
        let host = NSHostingView(rootView: control.optionToggle(".*", isOn: .constant(false), help: name))
        let frame = NSRect(x: 0, y: 0, width: 180, height: 52)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.title = UUID().uuidString
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        for enabled in [false, true] {
            host.rootView = control.optionToggle(".*", isOn: .constant(enabled), help: name)
            host.layoutSubtreeIfNeeded()
            host.display()
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            var labels: [FindControl] = []
            var found: Bool?
            repeat {
                await Task.yield()
                labels = findControls(in: window.title)
                found = labels.first { $0.label == name || $0.title == name }?.value
                if found == enabled {
                    break
                }
                try await Task.sleep(for: .milliseconds(20))
            } while ContinuousClock.now < deadline
            #expect(found == enabled, "Find option values in \(labels)")
        }
    }

    private struct FindControl {
        let id: String
        let label: String?
        let title: String?
        let value: Bool?
    }

    private func findControls(in title: String) -> [FindControl] {
        func attribute(_ key: String, in element: AXUIElement) -> CFTypeRef? {
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
        }
        let app = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let windows = attribute(kAXWindowsAttribute, in: app) as? [AXUIElement],
              let window = windows.first(where: { attribute(kAXTitleAttribute, in: $0) as? String == title })
        else { return [] }
        var nodes = [window]
        var controls: [FindControl] = []
        for _ in 0 ..< 96 {
            guard let node = nodes.popLast() else { break }
            let label = attribute(kAXDescriptionAttribute, in: node) as? String
            let text = attribute(kAXTitleAttribute, in: node) as? String
            let value = attribute(kAXValueAttribute, in: node) as? NSNumber
            let id = attribute(kAXIdentifierAttribute, in: node) as? String ?? ""
            controls.append(FindControl(id: id, label: label, title: text, value: value?.boolValue))
            if let children = attribute(kAXChildrenAttribute, in: node) as? [AXUIElement] {
                nodes.append(contentsOf: children)
            }
        }
        return controls
    }
}
