import AppKit
import EditorCore
import Foundation
@testable import MacDown2
import Math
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
        func showsEquation() -> Bool {
            let selector = NSSelectorFromString("accessibilityLabel")
            return HeadingNativeHarness.nodes(in: mounted.content).contains { node in
                node.responds(to: selector) && (node.perform(selector)?.takeUnretainedValue() as? String) == label
            }
        }
        try await HeadingNativeHarness.wait(in: mounted, stage: "equation and heading before composition") {
            await HeadingNativeHarness.hasLink(label: "Current") && showsEquation()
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
            await !HeadingNativeHarness.hasLink(label: "Current") && !showsEquation()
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
            await HeadingNativeHarness.hasLink(label: "Current") && showsEquation()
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
