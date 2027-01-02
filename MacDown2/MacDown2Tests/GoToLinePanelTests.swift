import AppKit
import AppSettings
import EditorCore
import FileCore
import FileTree
import Foundation
import Highlighting
@testable import MacDown2
import Preview
import SwiftUI
import Testing
import Themes
import Workspace

/// Offset checks call the panel directly. Focus tests use the real field,
/// Return and the next key in the document window.
@MainActor
@Suite("GoToLinePanel")
struct GoToLinePanelTests {
    private struct Fixture {
        let coordinator: WindowCoordinator
        let controller: WindowController
        let textSystem: EditorTextSystem
    }

    private func makeFixture(text: String = "one\ntwo\nthree\nfour\nfive") throws -> Fixture {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let model = coordinator.makeWindowModel()
        let document = FileDocument(text: text, recoveryBuffer: coordinator.recoveryBuffer)
        model.tabStore.newTab(document: document)
        let tabID = try #require(model.tabStore.activeTab).id
        let controller = WindowController(
            model: model,
            coordinator: coordinator,
            themeController: ThemeController(),
            grammarRegistry: GrammarRegistry(),
            fileTreePreferences: coordinator.fileTreePreferences
        )
        coordinator.controllers = [controller]
        let textSystem = try #require(controller.editorStore.existingSystem(for: tabID.uuidString))
        return Fixture(coordinator: coordinator, controller: controller, textSystem: textSystem)
    }

    // MARK: - jump(to:)

    @Test func jumpsToASpecificLine() throws {
        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        defer { panel.close() }

        panel.jump(to: "3")

        let expectedOffset = "one\ntwo\n".utf16.count
        #expect(fixture.textSystem.selectedRange == NSRange(location: expectedOffset, length: 0))
    }

    @Test func jumpsToALineAndColumn() throws {
        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        defer { panel.close() }

        panel.jump(to: "2:3")

        let expectedOffset = "one\ntw".utf16.count
        #expect(fixture.textSystem.selectedRange == NSRange(location: expectedOffset, length: 0))
    }

    @Test func outOfRangeLineClampsToTheLastLine() throws {
        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        defer { panel.close() }

        panel.jump(to: "999")

        let expectedOffset = "one\ntwo\nthree\nfour\n".utf16.count
        #expect(fixture.textSystem.selectedRange == NSRange(location: expectedOffset, length: 0))
    }

    @Test(arguments: [true, false])
    func synchronizesTheClampedSourceLineInTheCurrentMarkdownPreview(sourceMatches: Bool) async throws {
        let source = "# First\n\n## Last"
        let fixture = try makeFixture(text: source)
        let tabID = try #require(fixture.controller.model.tabStore.activeTabID)
        let parse = fixture.controller.parseStore.session(for: tabID.uuidString)
        // The mounted view owns an initial parse. Let it publish before
        // seeding the stale-source case so its task cannot revoke the test parse.
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while parse.publishedText != source || parse.isParsing {
            try #require(ContinuousClock.now < deadline, "The window did not publish its initial Markdown source")
            fixture.controller.window?.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
        let published = sourceMatches ? source : "# Earlier source"
        if !sourceMatches {
            _ = try #require(await parse.parseNow(published))
        }
        let document = try #require(parse.document)
        let scroll = ScrollSyncController(map: ScrollSyncMap(blocks: PreviewBlock.blocks(
            from: document,
            text: published
        )))
        fixture.controller.markdownPreviewNavigation.mounted = (tabID, scroll)

        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        defer { panel.close() }
        panel.jump(to: "999")

        #expect(fixture.textSystem.lineIndex.line(atUTF16Offset: fixture.textSystem.selectedRange.location) == 3)
        #expect(scroll.targetPreviewBlock?.blockIndex == (sourceMatches ? 1 : nil))
    }

    @Test func malformedInputDefaultsToLineOne() throws {
        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        defer { panel.close() }

        panel.jump(to: "not a number")

        #expect(fixture.textSystem.selectedRange == NSRange(location: 0, length: 0))
    }

    @Test func aLeadingColonMeansColumnOnTheDefaultLineNotALineNumber() throws {
        // Dropping the empty line component would turn ":3" into line 3.
        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        defer { panel.close() }

        panel.jump(to: ":3")

        let expectedOffset = fixture.textSystem.lineIndex.utf16Offset(
            forLine: 1,
            column: 3,
            in: fixture.textSystem.text as NSString
        )
        #expect(fixture.textSystem.selectedRange == NSRange(location: expectedOffset, length: 0))
    }
}

// MARK: - Reading after Preview Only

extension GoToLinePanelTests {
    @Test(arguments: [(80, 5, false), (80, 5, true), (127, 5, false), (127, 99, false)])
    func splitUsesTheJumpUnlessTheReaderMovedInPreview(
        destination: Int, column: Int, scrollAfterJump: Bool
    ) async throws {
        let harness = OutlineActionOwnershipTests()
        let headings = (0 ..< 128).map { String(format: "## Row %03d", $0) }
        let source = headings.joined(separator: "\r\n\r\n") + (column == 99 ? "" : "\r\n\r\n")
        let stride = ("## Row 000\r\n\r\n" as NSString).length
        try await harness.withEditor("jump.md", text: source) { coordinator, owner, editor, _, _ in
            let id = try #require(owner.model.tabStore.activeTabID)
            let navigation = owner.markdownPreviewNavigation
            owner.model.tabStore.setPreviewLayout(.previewOnly, for: id)
            try await harness.waitFor {
                editor.isDetachedFromEditorView && editor.textView.window == nil
                    && navigation.displayedFrame != nil && navigation.mounted?.scroll.map.entries.count == 128
            }
            let scroll = try #require(navigation.mounted?.scroll)
            let panel = GoToLinePanel(coordinator: coordinator, originController: owner)
            defer { panel.close() }
            let responder = owner.window?.firstResponder
            // A source jump is well defined while the new Preview is
            // preparing. The displayed blocks have no authority yet.
            let frame = try #require(navigation.displayedFrame)
            let previous = scroll.lastVisibleSourceLine
            navigation.displayedFrame = nil
            panel.jump(to: "11:3")
            #expect(editor.selectedRange == NSRange(location: 5 * stride + 2, length: 0))
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == 5 * stride)
            #expect(scroll.lastVisibleSourceLine == previous)
            navigation.displayedFrame = frame

            let line = destination * 2 + 1
            panel.jump(to: "\(line):\(column)")
            let caret = NSRange(location: min(source.utf16.count, destination * stride + column - 1), length: 0)
            #expect(editor.selectedRange == caret)
            #expect(owner.window?.firstResponder === responder)
            #expect(scroll.lastVisibleSourceLine == line)
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == destination * stride)
            try await harness.waitFor { !scroll.isJumping }
            if scrollAfterJump {
                scroll.previewVisibleBlockDidChange(index: 24, offsetWithinBlock: 0)
                try await harness.waitFor { scroll.targetSourceLine == nil }
            }
            let row = scrollAfterJump ? 24 : destination
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == row * stride)
            owner.model.tabStore.setPreviewLayout(.split(fraction: 0.5), for: id)
            try await harness.waitFor {
                editor.textView.window === owner.window && editor.canApplyCommandEdit
                    && !editor.isRestoringReadingPosition
            }
            try await checkReturnedPage(editor, scroll, row: row, stride: stride)
            #expect(editor.selectedRange == caret)
            #expect(editor.text.utf8.elementsEqual(source.utf8))
        }
    }

    private func checkReturnedPage(
        _ editor: EditorTextSystem, _ scroll: ScrollSyncController, row: Int, stride: Int
    ) async throws {
        #expect(scroll.lastVisibleSourceLine == row * 2 + 1)
        if row == 127 {
            #expect(editor.topVisibleUTF16Offset < row * stride)
            #expect(editor.visibleUTF16Range?.contains(row * stride) == true)
            editor.scrollOffset = 0
            try await OutlineActionOwnershipTests().waitFor { scroll.lastVisibleSourceLine == 1 }
        } else {
            #expect(editor.topVisibleUTF16Offset / stride == row)
            // Revealing the previous heading can place it in the middle
            // of the editor. Its top line must not scroll Preview again.
            let harness = OutlineActionOwnershipTests()
            scroll.previewVisibleBlockDidChange(index: row - 1, offsetWithinBlock: 0)
            try await harness.waitFor { scroll.targetSourceLine == nil }
            #expect(editor.visibleUTF16Range?.contains((row - 1) * stride) == true)
            #expect(scroll.lastVisibleSourceLine == (row - 1) * 2 + 1)
            editor.scrollOffset = 0
            try await harness.waitFor { scroll.lastVisibleSourceLine == 1 }
        }
    }

    @Test func previewOnlyRejectsADifferentRetainedSource() async throws {
        let harness = OutlineActionOwnershipTests()
        let source = "# Å\n\n# Destination"
        try await harness.withEditor("stale.md", text: source) { coordinator, owner, editor, _, _ in
            let id = try #require(owner.model.tabStore.activeTabID)
            owner.model.tabStore.setPreviewLayout(.previewOnly, for: id)
            try await harness.waitFor { editor.isDetachedFromEditorView && editor.textView.window == nil }
            editor.setText("# Å\n\n# Destination")
            try #require(editor.text == source && !editor.text.utf8.elementsEqual(source.utf8))
            let initial = editor.viewportSnapshot()
            let panel = GoToLinePanel(coordinator: coordinator, originController: owner)
            defer { panel.close() }
            panel.jump(to: "3")
            #expect(editor.viewportSnapshot() == initial)
            #expect(owner.model.activeDocument?.text.utf8.elementsEqual(source.utf8) == true)
        }
    }
}

// MARK: - Keyboard ownership and panel lifecycle

extension GoToLinePanelTests {
    @Test(arguments: [UInt16(36), UInt16(76)], [false, true])
    func returnFromOutlineLetsTheNextKeyEditTheDestination(keyCode: UInt16, composing: Bool) async throws {
        let harness = OutlineActionOwnershipTests()
        let source = "# A\n\n# B\n"
        try await harness.withEditor("note.md", text: source) { coordinator, owner, editor, _, _ in
            let window = try #require(owner.window)
            try await harness.waitFor { window.isKeyWindow && owner.outlineController.items.count == 2 }
            coordinator.focusOutline(in: owner)
            try await harness.waitFor { window.firstResponder is NSTableView }

            coordinator.toggleGoToLine()
            let panel = try #require(coordinator.goToLinePanel)
            defer { panel.close() }
            try await harness.waitFor {
                panel.isKeyWindow && (panel.firstResponder as? NSTextView)?.isFieldEditor == true
            }
            if composing {
                let initial = editor.selectedRange
                try await harness.confirmFieldInput("3", in: panel, keyCode: keyCode)
                try #require(coordinator.goToLinePanel === panel)
                #expect(editor.selectedRange == initial)
                #expect(editor.text == source)
            } else {
                let field = try #require(panel.firstResponder as? NSTextView)
                field.insertText("3", replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            try #require(window.firstResponder is NSTableView)
            try harness.sendReturn(to: panel, keyCode: keyCode)
            try await harness.waitFor { coordinator.goToLinePanel == nil && window.isKeyWindow }
            try #require(editor.selectedRange == NSRange(location: 5, length: 0))
            #expect(window.firstResponder === editor.textView)
            #expect(coordinator.canPerformMarkdownEditingCommand)

            // Send the key to the window. Inserting directly into the text
            // view would bypass the responder that swallowed the key.
            let key = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "r", charactersIgnoringModifiers: "r",
                isARepeat: false, keyCode: 15
            ))
            window.sendEvent(key)
            #expect(editor.text == "# A\n\nr# B\n")
            #expect(owner.model.activeDocument?.text == editor.text)
            try #require(editor.undoManager.canUndo)
            editor.undoManager.undo()
            #expect(editor.text == source)
            #expect(owner.model.activeDocument?.text == source)
        }
    }

    @Test func aJumpCannotInterruptMarkedSourceText() async throws {
        let harness = OutlineActionOwnershipTests()
        let source = "# A\n\n# B\n"
        try await harness.withEditor("composing.md", text: source) { coordinator, owner, editor, _, _ in
            let panel = GoToLinePanel(coordinator: coordinator, originController: owner)
            defer { panel.close() }
            let view = editor.textView
            let marked = NSRange(location: 2, length: 1)
            view.setMarkedText("A", selectedRange: NSRange(location: 1, length: 0), replacementRange: marked)
            defer { view.unmarkText() }
            let selection = editor.selectedRange
            try #require(view.hasMarkedText())
            panel.jump(to: "3")
            #expect(view.markedRange() == marked)
            #expect(editor.selectedRange == selection)
            #expect(editor.text == source)
        }
    }

    @Test func aLateSubmitFromAClosedPanelCannotMoveTheSelection() throws {
        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        fixture.coordinator.goToLinePanel = panel
        let host = try #require(panel.contentView as? NSHostingView<GoToLineView>)
        let submit = host.rootView.onSubmit
        panel.close()
        let replacement = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        fixture.coordinator.goToLinePanel = replacement
        defer { replacement.close() }
        let selection = fixture.textSystem.selectedRange
        withExtendedLifetime(panel) { submit("3") }
        #expect(fixture.textSystem.selectedRange == selection)
        #expect(fixture.coordinator.goToLinePanel === replacement)
    }

    @Test func switchingAwayAndBackInvalidatesTheOpenPanel() throws {
        let fixture = try makeFixture()
        let tabs = fixture.controller.model.tabStore
        let original = try #require(tabs.activeTabID)
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        defer { panel.close() }
        tabs.newTab()
        tabs.activate(original)
        let editor = try #require(fixture.controller.editorStore.existingSystem(for: original.uuidString))
        let selection = editor.selectedRange
        try #require(selection.location == 0)
        panel.jump(to: "3")
        #expect(editor.selectedRange == selection)
    }

    @Test func closingThePanelReleasesTheCoordinatorsStrongReference() throws {
        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        fixture.coordinator.goToLinePanel = panel

        panel.close()

        #expect(fixture.coordinator.goToLinePanel == nil)
    }

    @Test func closingTheOriginWindowClosesAnOpenGoToLinePanel() throws {
        // The panel belongs to its original window, like the command palette.
        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        fixture.coordinator.goToLinePanel = panel
        defer { panel.close() }

        fixture.coordinator.removeController(fixture.controller)

        #expect(fixture.coordinator.goToLinePanel == nil)
    }

    @Test func jumpDoesNothingIfThereIsNoOriginController() {
        let orphanCoordinator = FolderSearchTestSupport.makeCoordinator()
        let panel = GoToLinePanel(coordinator: orphanCoordinator, originController: nil)
        defer { panel.close() }
        panel.jump(to: "3")
    }

    @Test func surroundingSpacesAreIgnored() {
        #expect(GoToLinePanel.parse(" 4 ").line == 4)
        let both = GoToLinePanel.parse(" 4 : 2 ")
        #expect(both.line == 4)
        #expect(both.column == 2)
    }

    @Test func aNumberTooLargeForIntSaturatesInsteadOfJumpingToLineOne() throws {
        let huge = "99999999999999999999"
        #expect(GoToLinePanel.parse(huge).line == Int.max)
        #expect(GoToLinePanel.parse("2:\(huge)").column == Int.max)

        let fixture = try makeFixture()
        let panel = GoToLinePanel(coordinator: fixture.coordinator, originController: fixture.controller)
        defer { panel.close() }
        panel.jump(to: huge)

        #expect(fixture.textSystem.selectedRange.location == ("one\ntwo\nthree\nfour\n" as NSString).length)
    }

    @Test func nonNumericInputStillDefaultsToLineOne() {
        #expect(GoToLinePanel.parse("abc").line == 1)
        #expect(GoToLinePanel.parse("12abc").line == 1)
        #expect(GoToLinePanel.parse("").line == 1)
    }
}
