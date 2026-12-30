import AppKit
@testable import EditorCore
import Foundation
@testable import Highlighting
@testable import MacDown2
@testable import Preview
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    @Test("An editor jump after replacement uses the new lines before Preview can reparse",
          arguments: Previous.allCases)
    func splitFollowsAReplacementBeforeParsing(_ previous: Previous) async throws {
        let before = switch previous {
        case .small: "# Before\r\n"
        case .blank: "\r\n"
        case .sameLines: String(repeating: "abcdefghijklmn\r\na\r\n", count: 900)
        case .sameLength: String(repeating: "01234567890123456\r\n", count: 900)
        }
        let mounted = try await HeadingNativeHarness.mount(
            source: before, layout: .split(fraction: 0.5), sidebarVisible: false
        )
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let owner = mounted.fixture.controller
        let identity = mounted.fixture.tabID.uuidString
        let session = owner.parseStore.session(for: identity)
        try await requireInitialLayout(in: mounted, previous: previous, source: before)
        let editor = try #require(owner.editorStore.existingSystem(for: identity))
        let scroll = try #require(owner.markdownPreviewNavigation.mounted?.scroll)
        try #require(mounted.window.makeFirstResponder(editor.textView))
        let text = (0 ..< 900).map { String(format: "## Section %04d\r\n\r\n", $0) }.joined()
        if previous == .sameLength || previous == .sameLines {
            try #require(before.utf16.count == text.utf16.count)
        }
        let target = (text as NSString).range(of: "## Section 0810")
        let prior = try #require(session.document)
        if previous == .sameLines {
            scroll.previewContentOffsetDidChange(400)
            try #require(scroll.targetSourceLine == 1)
            scroll.targetSourceLine = nil
        }
        editor.textView.insertText(text, replacementRange: NSRange(location: 0, length: before.utf16.count))
        try #require(editor.text.utf8.elementsEqual(text.utf8))
        editor.scrollToVisible(utf16Range: target)
        try #require(session.document?.revision == prior.revision)
        let offset = try #require(editor.viewportSnapshot().topVisibleUTF16Offset)
        try #require(offset > (text as NSString).range(of: "## Section 0740").location)
        let line = editor.lineIndex.line(atUTF16Offset: offset)
        let oldLine = prior.sourceMap.line(atUTF16Offset: offset)
        #expect((oldLine == line) == (previous == .sameLines))
        #expect(scroll.lastVisibleSourceLine == line)
        #expect(scroll.restoredPreviewTarget()?.offsetWithinBlock == nil)
        try await HeadingNativeHarness.wait(in: mounted, stage: "replacement Preview") {
            session.publishedText?.utf8.elementsEqual(text.utf8) == true &&
                !session.isParsing && scroll.map.entries.count == 900
        }
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: 740)
    }

    private func requireInitialLayout(
        in mounted: HeadingNativeHarness.Mounted, previous: Previous, source: String
    ) async throws {
        let owner = mounted.fixture.controller
        let session = owner.parseStore.session(for: mounted.fixture.tabID.uuidString)
        let navigation = owner.markdownPreviewNavigation
        try await HeadingNativeHarness.wait(in: mounted, stage: "initial Preview frame") {
            guard let rendered = navigation.displayedFrame, let parsed = session.document,
                  rendered == PreviewResourceParsedFrame(parserIdentity: session.identity, document: parsed),
                  let scroll = navigation.mounted?.scroll, navigation.mounted?.tabID == mounted.fixture.tabID,
                  !session.isParsing, session.publishedText == source else { return false }
            switch previous {
            case .blank: return scroll.map.entries.isEmpty
            case .small: return scroll.map.entries.first?.lineRange == 1 ... 1
            case .sameLength: return scroll.map.entries.first?.lineRange == 1 ... 900
            case .sameLines: return scroll.map.entries.first?.lineRange == 1 ... 1800 &&
                (scroll.blockHeights[0] ?? 0) > 400
            }
        }
    }

    enum Previous: CaseIterable { case small, blank, sameLength, sameLines }
}

extension SessionViewStateRoundTripTests {
    @Test(
        "Typing and Undo preserve the last visible insertion with and without a final line break",
        arguments: [true, false]
    )
    func emptyRowAfterNativeUndo(_ trailingBreak: Bool) async throws {
        let body = "A **bold** span, a value of `ten`, "
            + "and a note in multiple scripts. こんにちは 🌕 café e\u{301}.\r\n\r\n"
            + "~~~javascript\r\nconst interval = x => x * 3;\r\n~~~\r\n\r\n"
        let source = "# After changes\r\n\r\n" + String(repeating: body, count: 1152)
            + "## End of test\r\n\r\nTail marker ✓" + (trailingBreak ? "\r\n" : "")
        let mounted = try await HeadingNativeHarness.mount(
            source: source, layout: .split(fraction: 0.5), sidebarVisible: true
        )
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        mounted.window.setFrame(NSRect(x: 0, y: 50, width: 1024, height: 687), display: true)
        let owner = mounted.fixture.controller
        let identity = mounted.fixture.tabID.uuidString
        let editor = try #require(owner.editorStore.existingSystem(for: identity))
        let view = editor.textView
        let manager = editor.undoManager
        let session = owner.parseStore.session(for: identity)
        try await HeadingNativeHarness.wait(in: mounted, stage: "committed final line") {
            session.publishedText == source && !session.isParsing && !editor.isRestoringReadingPosition &&
                owner.markdownPreviewNavigation.displayedFrame != nil
        }
        try #require(mounted.window.makeFirstResponder(view))
        let tail = NSRange(location: source.utf16.count, length: 0)
        editor.revealSelection(utf16Range: tail, flash: false)
        try await requireLastRow(in: mounted, editor: editor, text: source, step: "Initial")
        manager.groupsByEvent = false
        defer { manager.groupsByEvent = true }
        manager.beginUndoGrouping()
        view.insertText("z", replacementRange: NSRange(location: NSNotFound, length: 0))
        manager.endUndoGrouping()
        try await requireLastRow(in: mounted, editor: editor, text: source + "z", step: "Typing")
        manager.undo()
        try await requireLastRow(in: mounted, editor: editor, text: source, step: "Undo typing")
    }

    private func requireLastRow(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, text: String, step: String
    ) async throws {
        let session = mounted.fixture.controller.parseStore.session(for: mounted.fixture.tabID.uuidString)
        let scroll = try #require(editor.scrollView)
        try await HeadingNativeHarness.wait(in: mounted, stage: step) {
            !session.isParsing && session.publishedText?.utf8.elementsEqual(text.utf8) == true
        }
        await editor.frameSyncTask?.value
        try await requireCurrentPaint(in: mounted, editor: editor)
        mounted.content.layoutSubtreeIfNeeded()
        mounted.window.displayIfNeeded()
        try #require(editor.text.utf8.elementsEqual(text.utf8))
        let range = NSRange(location: text.utf16.count, length: 0)
        try #require(editor.selectedRange == range)
        let rect = try #require(editor.insertionRect(range, in: scroll))
        let visible = scroll.contentView.bounds
        #expect(
            rect.height > 0 && rect.minY >= visible.minY && rect.maxY <= visible.maxY,
            "\(step), \(rect) outside \(visible)"
        )
    }

    private func requireCurrentPaint(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem
    ) async throws {
        let owner = mounted.fixture.controller
        let tab = try #require(owner.model.tabStore.activeTab)
        let identity = tab.id.uuidString
        try #require(tab.id == mounted.fixture.tabID && owner.highlightStore.liveIdentities.contains(identity))
        let highlighter = try #require(owner.highlightStore.highlighter(
            for: identity, textSystem: editor, languageID: tab.syntaxFormat.highlightLanguageID,
            theme: owner.themeController.current
        ) as? NeonSyntaxHighlighter)
        let viewport = try #require(highlighter.viewportSession)
        let painter = try #require(highlighter.viewportPainter)
        await viewport.waitForPendingParse()
        try await HeadingNativeHarness.wait(in: mounted, stage: "styled last viewport") {
            !painter.hasPendingCoverageCheck && !viewport.visibleTokens().isEmpty
        }
    }
}

extension SessionViewStateRoundTripTests {
    @Test("A multi-selection edit and its history show the primary in both panes", arguments: ["Changed", "New"])
    func primaryInSplitAfterEdit(_ word: String) async throws {
        let text = (0 ..< 260).map { String(format: "## Section %04d\r\n\r\n", $0) }.joined()
        let mid = (text as NSString).range(of: "## Section 0120")
        let ranges = ["Section 0050", "Section 0232"].map { phrase in
            NSRange(location: (text as NSString).range(of: phrase).location, length: 7)
        }
        let expected = text.replacingOccurrences(of: "Section 0050", with: word + " 0050")
            .replacingOccurrences(of: "Section 0232", with: word + " 0232")
        let mounted = try await HeadingNativeHarness.mount(
            source: text, layout: .split(fraction: 0.5), sidebarVisible: false
        )
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let owner = mounted.fixture.controller
        let identity = mounted.fixture.tabID.uuidString
        let editor = try #require(owner.editorStore.existingSystem(for: identity))
        let session = owner.parseStore.session(for: identity)
        let manager = editor.undoManager
        try await HeadingNativeHarness.wait(in: mounted, stage: "split headings") {
            session.publishedText == text && !session.isParsing &&
                owner.markdownPreviewNavigation.mounted?.scroll.map.entries.count == 260
        }
        let scroll = try #require(owner.markdownPreviewNavigation.mounted?.scroll)
        try #require(mounted.window.makeFirstResponder(editor.textView))
        let selection = EditorSelectionSet(ranges: ranges, primaryIndex: 0)
        editor.selectionSet = selection
        manager.groupsByEvent = false
        defer { manager.groupsByEvent = true }
        for step in ["edit", "undo", "redo"] {
            editor.scrollToVisible(utf16Range: mid)
            try #require(editor.topVisibleUTF16Offset > ranges[0].location * 2)
            try #require((scroll.lastVisibleSourceLine ?? 0) > 200)
            switch step {
            case "edit":
                try #require(editor.selectionSet == selection)
                performMultipleEdit(word, in: editor)
            case "undo": manager.undo()
            default: manager.redo()
            }
            let source = step == "undo" ? text : expected
            try #require(editor.text.utf8.elementsEqual(source.utf8))
            try #require(editor.selectionSet.isMultiple)
            let line = editor.lineIndex.line(atUTF16Offset: editor.topVisibleUTF16Offset)
            #expect((65 ... 101).contains(line), "\(step): editor at \(line)")
            #expect(scroll.lastVisibleSourceLine == line, "\(step): settled line")
            try await HeadingNativeHarness.wait(in: mounted, stage: step) {
                session.publishedText?.utf8.elementsEqual(source.utf8) == true && !session.isParsing
            }
            try await requireAlignedViewport(in: mounted, editor: editor, minimum: 30)
        }
    }

    private func performMultipleEdit(_ word: String, in editor: EditorTextSystem) {
        editor.undoManager.beginUndoGrouping()
        editor.textView.insertText(word, replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.undoManager.endUndoGrouping()
    }
}

extension SessionViewStateRoundTripTests {
    @Test("A two-word edit without scrolling preserves the offset selected in Preview")
    func unchangedClipDuringMultipleEdit() async throws {
        let body = (0 ..< 120).map { String(format: "cat %03d\r\n", $0) }.joined()
        let text = "~~~\r\n" + body + "~~~\r\n"
        let mounted = try await HeadingNativeHarness.mount(
            source: text, layout: .split(fraction: 0.5), sidebarVisible: false
        )
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let owner = mounted.fixture.controller
        let identity = mounted.fixture.tabID.uuidString
        let editor = try #require(owner.editorStore.existingSystem(for: identity))
        let navigation = owner.markdownPreviewNavigation
        try await HeadingNativeHarness.wait(in: mounted, stage: "one large block") {
            guard let scroll = navigation.mounted?.scroll else { return false }
            return scroll.map.entries.first?.lineRange == 1 ... 122 && (scroll.blockHeights[0] ?? 0) > 600
        }
        let scroll = try #require(navigation.mounted?.scroll)
        let height = try #require(scroll.blockHeights[0])
        try #require(mounted.window.makeFirstResponder(editor.textView))
        let ranges = ["cat 004", "cat 006"].map { phrase in
            NSRange(location: (text as NSString).range(of: phrase).location, length: 3)
        }
        editor.selectionSet = EditorSelectionSet(ranges: ranges, primaryIndex: 0)
        let offset = height * 5.5 / 122
        scroll.previewVisibleBlockDidChange(index: 0, offsetWithinBlock: offset)
        try #require(scroll.targetSourceLine == 6)
        scroll.targetSourceLine = nil
        let start = editor.topVisibleUTF16Offset
        try #require(start == 0)
        try #require(scroll.restoredPreviewTarget()?.offsetWithinBlock == offset)
        performMultipleEdit("dog", in: editor)
        try #require(editor.text.contains("dog 004") && editor.text.contains("dog 006"))
        try #require(editor.topVisibleUTF16Offset == start)
        #expect(scroll.restoredPreviewTarget()?.offsetWithinBlock == offset)
    }
}
