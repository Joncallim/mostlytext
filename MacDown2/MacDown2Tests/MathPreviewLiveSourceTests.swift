import AppKit
import EditorCore
import Foundation
@testable import MacDown2
import Math
import SwiftUI
import Testing

/// Native host only: the production provider must read the registered model,
/// actual editor and existing parser rather than a captured SwiftUI value.
@MainActor
struct MathPreviewLiveSourceTests {
    /// Mount the registered TextKit editor directly so these adapter controls
    /// do not race unrelated SwiftUI initial parsing or layout tasks. App-shell
    /// mount/layout acceptance remains a separate native journey.
    static func makeMountedController(text: String) throws -> TextFilterCoordinatorTests.Fixture {
        let fixture = try TextFilterCoordinatorTests.makeController(text: text, mountWorkspace: false)
        do {
            let window = try #require(fixture.controller.window)
            let system = try #require(fixture.controller.editorStore.existingSystem(for: fixture.tabID.uuidString))
            window.contentViewController = nil
            let scroll = NSScrollView(frame: window.contentLayoutRect)
            scroll.documentView = system.textView
            window.contentView = scroll
            system.setAwaitingEditorView(false)
            return fixture
        } catch {
            dispose(fixture)
            throw error
        }
    }

    static func dispose(_ fixture: TextFilterCoordinatorTests.Fixture) {
        let window = fixture.controller.window
        window?.isReleasedWhenClosed = false
        window?.orderOut(nil)
        window?.close()
        window?.contentViewController = nil
        fixture.coordinator.controllers.removeAll { $0 === fixture.controller }
    }

    @Test func anEditorOnlyEditCannotBorrowTheUnchangedModelAndPublishedParse() async throws {
        let fixture = try Self.makeMountedController(text: "$x$")
        defer { Self.dispose(fixture) }
        let controller = fixture.controller
        let identity = fixture.tabID.uuidString
        let parse = controller.parseStore.session(for: identity)
        await parse.parseNow("$x$")
        let live = try #require(fixture.coordinator.mathLiveSource(in: controller.model, identity: identity))
        let binding = MathPreviewSourceBinding(stamp: live.stamp, source: live.publishedText)
        #expect(binding.isCurrent(live))
        let editor = try #require(controller.editorStore.existingSystem(for: identity))
        editor.textView.string = "$y$"
        let changed = try #require(fixture.coordinator.mathLiveSource(in: controller.model, identity: identity))
        #expect(changed.modelText == "$x$" && changed.publishedText == "$x$")
        #expect(changed.editorText == "$y$")
        #expect(!binding.isCurrent(changed))
    }

    @Test func aNontextGenerationChangeAndParserReplacementInvalidateOldAuthority() async throws {
        let fixture = try Self.makeMountedController(text: "$x$")
        defer { Self.dispose(fixture) }
        let controller = fixture.controller
        let identity = fixture.tabID.uuidString
        let parse = controller.parseStore.session(for: identity)
        await parse.parseNow("$x$")
        let live = try #require(fixture.coordinator.mathLiveSource(in: controller.model, identity: identity))
        let binding = MathPreviewSourceBinding(stamp: live.stamp, source: live.publishedText)
        controller.model.tabStore.updateActiveDocument { $0.updatingText($0.text).markClean() }
        let saved = try #require(fixture.coordinator.mathLiveSource(in: controller.model, identity: identity))
        #expect(saved.publishedText == live.publishedText && saved.stamp.parseIdentity == live.stamp.parseIdentity)
        #expect(saved.stamp.mutationGeneration != live.stamp.mutationGeneration)
        #expect(!binding.isCurrent(saved))
        controller.parseStore.evict(identity)
        #expect(fixture.coordinator.mathLiveSource(in: controller.model, identity: identity) == nil)
        await controller.parseStore.session(for: identity).parseNow("$x$")
        let replacement = try #require(fixture.coordinator.mathLiveSource(in: controller.model, identity: identity))
        #expect(replacement.stamp.parseIdentity != live.stamp.parseIdentity)
        #expect(!binding.isCurrent(replacement))
    }

    @Test func removedWindowsAndUnknownTabsCannotCreateFreshAuthority() async throws {
        let fixture = try Self.makeMountedController(text: "$x$")
        defer { Self.dispose(fixture) }
        let controller = fixture.controller
        let identity = fixture.tabID.uuidString
        await controller.parseStore.session(for: identity).parseNow("$x$")
        #expect(fixture.coordinator.mathLiveSource(in: controller.model, identity: identity) != nil)
        let foreign = UUID().uuidString
        #expect(fixture.coordinator.mathLiveSource(in: controller.model, identity: foreign) == nil)
        #expect(controller.parseStore.existingSession(for: foreign) == nil)
        #expect(controller.editorStore.existingSystem(for: foreign) == nil)
        fixture.coordinator.controllers = []
        #expect(fixture.coordinator.mathLiveSource(in: controller.model, identity: identity) == nil)
    }
}

extension MathPreviewLiveSourceTests {
    @Test func aParseWhileMarkedRecoversBothPreviewActionsAfterCancellation() async throws {
        let source = "[TOC]\n\n# Current\n\nInline $x^2$.\n"
        let mounted = try await HeadingNativeHarness.mount(source: source, layout: .split(fraction: 0.5))
        defer { Self.dispose(mounted.fixture) }
        let controller = mounted.fixture.controller
        let id = mounted.fixture.tabID.uuidString
        let editor = try #require(controller.editorStore.existingSystem(for: id))
        let label = MathDiagnosticText.equationLabel("x^2", isDisplay: false)
        try await HeadingNativeHarness.wait(in: mounted, stage: "equation and heading before composition") {
            await HeadingNativeHarness.hasLink(label: "Current") && Self.showsEquation(label, in: mounted)
        }
        let parser = try #require(controller.parseStore.existingSession(for: id))
        let before = try #require(parser.document?.revision)
        let generation = controller.model.activeDocument?.mutationGeneration
        let view = editor.textView
        let insertion = NSRange(location: source.utf16.count, length: 0)
        try #require(mounted.window.makeFirstResponder(view))
        editor.selectedRange = insertion
        let undo = view.undoManager?.canUndo
        let marked = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: marked)
        try #require(view.hasMarkedText())
        let next = try #require(await parser.parseNow(source))
        #expect(next.revision > before)
        try await HeadingNativeHarness.wait(in: mounted, stage: "stale actions retired during composition") {
            await !HeadingNativeHarness.hasLink(label: "Current") && !Self.showsEquation(label, in: mounted)
        }
        try #require(view.hasMarkedText())
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: marked)
        #expect(!view.hasMarkedText())
        #expect(editor.text.utf8.elementsEqual(source.utf8))
        #expect(controller.model.activeDocument?.text.utf8.elementsEqual(source.utf8) == true)
        #expect(controller.model.activeDocument?.mutationGeneration == generation)
        #expect(editor.selectedRange == insertion)
        #expect(view.undoManager?.canUndo == undo)
        try await HeadingNativeHarness.wait(in: mounted, stage: "equation and heading after cancellation") {
            await HeadingNativeHarness.hasLink(label: "Current") && Self.showsEquation(label, in: mounted)
        }
        #expect(parser.document?.revision == next.revision)
        #expect(!parser.isParsing)
    }
}

extension MathPreviewLiveSourceTests {
    @Test func undoAfterCancellingMarkedTextTargetsThePriorAuthoredEdit() async throws {
        let original = "# Start\n"
        let mounted = try await HeadingNativeHarness.mount(source: original, layout: .split(fraction: 0.5))
        defer { Self.dispose(mounted.fixture) }
        let controller = mounted.fixture.controller
        let id = mounted.fixture.tabID.uuidString
        let editor = try #require(controller.editorStore.existingSystem(for: id))
        let view = editor.textView
        try #require(mounted.window.makeFirstResponder(view))
        let marked = NSRange(location: NSNotFound, length: 0)
        editor.selectedRange = NSRange(location: original.utf16.count, length: 0)
        view.insertText("X", replacementRange: marked)
        view.breakUndoCoalescing()
        try #require(editor.text == original + "X")
        try await HeadingNativeHarness.wait(in: mounted, stage: "edited text published") {
            controller.parseStore.existingSession(for: id)?.publishedText == original + "X"
        }
        view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: marked)
        try #require(view.hasMarkedText())
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: marked)
        try #require(!view.hasMarkedText())
        #expect(editor.text == original + "X")
        try #require(editor.undoManager.canUndo)
        editor.undoManager.undo()
        #expect(editor.text == original)
        #expect(!view.hasMarkedText())
        editor.undoManager.redo()
        #expect(editor.text == original + "X")
        #expect(!view.hasMarkedText())
    }
}

extension MathPreviewLiveSourceTests {
    @Test(arguments: ["commit", "unmark", "cancel", "cancelAtCaret", "replace", "replacementRange"])
    func markedInputKeepsUndoAndRedoForTheAuthoredEdit(path: String) throws {
        let original = "A👋🏼 e\u{301}\r\n"
        let fixture = try Self.makeMountedController(text: original)
        defer { Self.dispose(fixture) }
        let editor = try #require(fixture.controller.editorStore.existingSystem(for: fixture.tabID.uuidString))
        let view = editor.textView
        let undo = editor.undoManager
        let caret = NSRange(location: 1, length: 0)
        let emoji = (original as NSString).range(of: "👋🏼")
        let marked = NSRange(location: NSNotFound, length: 0)
        let replacing = path == "replace" || path == "replacementRange"
        try #require(fixture.controller.window?.makeFirstResponder(view) == true)
        if path.hasPrefix("cancel") {
            view.insertText("X", replacementRange: caret)
            view.breakUndoCoalescing()
            undo.undo()
            try #require(undo.canRedo)
        }
        editor.selectedRange = path == "replace" ? emoji : caret
        try #require(!undo.canUndo)
        let selection = NSRange(location: 1, length: 0)
        let firstRange = path == "cancelAtCaret" ? caret : marked
        view.setMarkedText(
            "に",
            selectedRange: selection,
            replacementRange: path == "replacementRange" ? emoji : firstRange
        )
        try #require(view.hasMarkedText())
        if !replacing {
            #expect(!undo.canUndo)
            #expect(undo.canRedo == path.hasPrefix("cancel"))
        }
        view.setMarkedText("にほ", selectedRange: NSRange(location: 2, length: 0), replacementRange: marked)
        try #require(view.hasMarkedText())
        if path.hasPrefix("cancel") {
            view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: marked)
            #expect(editor.text.utf8.elementsEqual(original.utf8))
            #expect(!undo.canUndo)
            try #require(undo.canRedo)
            undo.redo()
            #expect(editor.text == "AX👋🏼 e\u{301}\r\n")
            return
        }
        if path == "unmark" {
            view.unmarkText()
        } else {
            view.insertText("日本", replacementRange: marked)
        }
        let expected = (original as NSString).replacingCharacters(in: replacing ? emoji : caret,
                                                                  with: path == "unmark" ? "にほ" : "日本")
        try Self.checkReplay(editor, expected: expected, original: original)
    }

    private static func checkReplay(_ editor: EditorTextSystem, expected: String, original: String) throws {
        let undo = editor.undoManager
        let view = editor.textView
        try #require(!view.hasMarkedText())
        try #require(editor.text.utf8.elementsEqual(expected.utf8))
        try #require(undo.canUndo)
        undo.undo()
        #expect(editor.text.utf8.elementsEqual(original.utf8))
        #expect(!undo.canUndo)
        undo.redo()
        #expect(editor.text.utf8.elementsEqual(expected.utf8))
        #expect(!view.hasMarkedText())
    }
}

extension MathPreviewLiveSourceTests {
    static func showsEquation(_ label: String, in mounted: HeadingNativeHarness.Mounted) -> Bool {
        let selector = NSSelectorFromString("accessibilityLabel")
        return HeadingNativeHarness.nodes(in: mounted.content).contains { node in
            node.responds(to: selector) && (node.perform(selector)?.takeUnretainedValue() as? String) == label
        }
    }

    private static func localizedShell(_ fixture: TextFilterCoordinatorTests.Fixture) -> some View {
        let controller = fixture.controller
        return WorkspaceShellView(
            model: controller.model, editorStore: controller.editorStore, findStore: controller.findStore,
            highlightStore: controller.highlightStore, parseStore: controller.parseStore,
            jsonAnalysisStore: controller.jsonAnalysisStore, themeController: controller.themeController,
            outlineController: controller.outlineController, fileTreeModel: controller.fileTreeModel,
            folderSearchModel: controller.folderSearchModel, externalFileController: controller.externalFileController
        )
        .environment(\.windowCoordinator, fixture.coordinator)
        .environment(\.appSettings, fixture.coordinator.appSettings)
        .environment(\.previewResourceWindowState, controller.previewResourceState)
        .environment(\.markdownPreviewNavigation, controller.markdownPreviewNavigation)
    }

    @Test func changingThePreviewLocaleDuringMarkedInputRestoresThePreparedLinks() async throws {
        let source = "[TOC]\n\n# Current\n\nInline $x^2$.\n"
        let fixture = try TextFilterCoordinatorTests.makeController(text: source, mountWorkspace: false)
        defer { Self.dispose(fixture) }
        let controller = fixture.controller
        let window = try #require(controller.window)
        let id = fixture.tabID.uuidString
        controller.model.tabStore.setPreviewLayout(.split(fraction: 0.5), for: fixture.tabID)
        let shell = Self.localizedShell(fixture)
        let english = Locale(identifier: "en")
        let french = Locale(identifier: "fr")
        let host = NSHostingView(rootView: shell.environment(\.locale, english))
        window.contentViewController = nil
        window.contentView = host
        window.setContentSize(.init(width: 900, height: 600))
        window.animationBehavior = .none
        window.makeKeyAndOrderFront(nil)
        let mounted = HeadingNativeHarness.Mounted(fixture: fixture, window: window, content: host, source: source)
        let label = MathDiagnosticText.equationLabel("x^2", isDisplay: false, locale: english)
        let translated = MathDiagnosticText.equationLabel("x^2", isDisplay: false, locale: french)
        try #require(label != translated)
        try await HeadingNativeHarness.wait(in: mounted, stage: "initial language") {
            await HeadingNativeHarness.hasLink(label: "Current") && Self.showsEquation(label, in: mounted)
        }
        let editor = try #require(controller.editorStore.existingSystem(for: id))
        let parser = try #require(controller.parseStore.existingSession(for: id))
        let revision = try #require(parser.document?.revision)
        let view = editor.textView
        try #require(window.makeFirstResponder(view))
        editor.selectedRange = NSRange(location: source.utf16.count, length: 0)
        let marked = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: marked)
        host.rootView = shell.environment(\.locale, french)
        try await HeadingNativeHarness.wait(in: mounted, stage: "first language retired") {
            await !HeadingNativeHarness.hasLink(label: "Current") && !Self.showsEquation(label, in: mounted)
        }
        try #require(view.hasMarkedText())
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: marked)
        try await HeadingNativeHarness.wait(in: mounted, stage: "settled localized actions") {
            await HeadingNativeHarness.hasLink(label: "Current") && Self.showsEquation(translated, in: mounted)
        }
        #expect(parser.document?.revision == revision)
        #expect(editor.text.utf8.elementsEqual(source.utf8))
    }
}
