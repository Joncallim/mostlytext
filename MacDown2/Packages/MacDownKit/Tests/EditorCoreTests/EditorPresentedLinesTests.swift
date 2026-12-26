import AppKit
@testable import EditorCore
import Foundation
import Testing

struct EditorPresentedLinesTests {
    private func verify(_ lines: EditorPresentedLines, text: NSString) {
        let fresh = EditorLineIndex(text: text)
        #expect(lines.lineCount == fresh.lineCount)
        #expect(lines.utf16Length == fresh.utf16Length)
        let offsets = 0 ... text.length
        #expect(offsets.compactMap { lines.numberStarting(at: $0) == nil ? nil : $0 } == fresh.lineStartOffsets)
        #expect(offsets.map(lines.line(atUTF16Offset:)) == offsets.map(fresh.line(atUTF16Offset:)))
        #expect(lines.numberStarting(at: -1) == nil)
        #expect(lines.numberStarting(at: Int.max) == nil)
    }

    @Test(arguments: ["", "a\r\nb\rc\n", "\r\n\n\r", "\n\rx\n", "a\n\nb"])
    func changesMatchFreshScansAtEveryBoundary(_ source: String) {
        let original = source as NSString
        let index = EditorLineIndex(text: original)
        for start in 0 ... original.length {
            for end in start ... original.length {
                for input in ["", "\n", "\r", "仮", "\r\n", "é\n🧭", "e\u{301}\r"] {
                    let old = NSRange(location: start, length: end - start)
                    let live = original.replacingCharacters(in: old, with: input) as NSString
                    let span = start ..< start + input.utf16.count
                    let mark = EditorPresentedLines.Mark(index: index, text: live, span: span)
                    verify(EditorPresentedLines(index, mark: mark), text: live)
                }
            }
        }
    }

    @Test func aLongFirstLineAndManyFollowingLinesOnlyNeedTheInsertedStarts() {
        let original = String(repeating: "x", count: 1_000_000) + String(repeating: "\n", count: 100_000)
        let index = EditorLineIndex(text: original as NSString)
        let text = NSMutableString(string: original)
        text.insert("仮\n", at: 3)
        let mark = EditorPresentedLines.Mark(index: index, text: text, span: 3 ..< 5)
        let lines = EditorPresentedLines(index, mark: mark)
        #expect(mark.starts == [5])
        #expect(lines.lineCount == 100_002)
        #expect(lines.numberStarting(at: 1_000_003) == 3)
        #expect(lines.numberStarting(at: text.length) == lines.lineCount)
        #expect(index.utf16Length == 1_100_000)
    }
}

@MainActor
struct EditorMarkedLineTests {
    private let unset = NSRange(location: NSNotFound, length: 0)

    private func mounted(_ source: String, run: (EditorTextSystem, EditorTextView) throws -> Void) throws {
        let system = EditingAssistIntegrationSupport.makeSystem(text: source)
        let window = EditingAssistIntegrationSupport.mountInWindow(system)
        defer { window.orderOut(nil) }
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        defer { withExtendedLifetime(coordinator) {} }
        let view = try #require(system.textView as? EditorTextView)
        try #require(window.makeFirstResponder(view))
        try run(system, view)
    }

    private func verifyActive(_ system: EditorTextSystem) throws {
        try #require(system.textView.hasMarkedText())
        let presented = system.presentedLines
        try #require(presented.mark != nil)
        let live = EditorLineIndex(text: system.text as NSString)
        let offsets = 0 ... live.utf16Length
        #expect(presented.lineCount == live.lineCount)
        #expect(presented.utf16Length == live.utf16Length)
        #expect(offsets.map(presented.line(atUTF16Offset:)) == offsets.map(live.line(atUTF16Offset:)))
        #expect(offsets.compactMap { presented.numberStarting(at: $0) } == Array(1 ... live.lineCount))
        #expect(system.currentLogicalLine == live.line(atUTF16Offset: system.textView.selectedRange().location))
    }

    @Test(arguments: [false, true])
    func equalLengthMarkMovesALineBreakWithoutPublishing(_ commit: Bool) throws {
        let source = "A12\n34\n\nB\n"
        try mounted(source) { system, view in
            let index = system.lineIndex
            let revision = system.editRevision
            var published = 0
            system.textChangeObserver = { _ in published += 1 }
            system.selectedRange = NSRange(location: 1, length: 3)
            view.setMarkedText("x\ny", selectedRange: NSRange(location: 3, length: 0), replacementRange: unset)
            try verifyActive(system)
            #expect(system.text == "Ax\ny34\n\nB\n")
            #expect(system.lineIndex == index)
            #expect(system.editRevision == revision)
            #expect(published == 0)
            #expect(system.currentLogicalLine == 2)
            if commit {
                view.insertText("a\nb", replacementRange: unset)
                #expect(system.text == "Aa\nb34\n\nB\n")
            } else {
                view.cancelComposition()
                #expect(system.text == "A34\n\nB\n")
            }
            #expect(!view.hasMarkedText())
            #expect(view.markedLines == nil)
            #expect(system.lineIndex == EditorLineIndex(text: system.text as NSString))
        }
    }

    @Test func repeatedAndExplicitMarksStayLocalUntilUnmark() throws {
        try mounted("前\r\n1\n\n23🙂\n") { system, view in
            for input in ["に", "にほ", "🧭\n本"] {
                view.setMarkedText(input, selectedRange: NSRange(location: input.utf16.count, length: 0),
                                   replacementRange: unset)
                try verifyActive(system)
            }
            let next = (system.text as NSString).range(of: "23")
            try #require(next.location != NSNotFound)
            view.setMarkedText("同\n", selectedRange: NSRange(location: 1, length: 0), replacementRange: next)
            try verifyActive(system)
            view.unmarkText()
            #expect(view.markedLines == nil)
            #expect(system.lineIndex == EditorLineIndex(text: system.text as NSString))
        }
    }

    @Test func aSecondReplacementFarFromTheFirstCommitsBothLineChanges() throws {
        let source = "A12\n34\n\none\ntwo\nthree\nfour\nend 56\n"
        try mounted(source) { system, view in
            system.selectedRange = NSRange(location: 1, length: 3)
            view.setMarkedText("x\ny", selectedRange: NSRange(location: 3, length: 0), replacementRange: unset)
            try verifyActive(system)
            let next = (system.text as NSString).range(of: "56")
            try #require(next.location != NSNotFound)
            view.setMarkedText("次\n", selectedRange: NSRange(location: 2, length: 0), replacementRange: next)
            try verifyActive(system)
            let beforeCommit = system.text
            var untracked = false
            system.textChangeObserver = { change in
                if case .untracked = change {
                    untracked = true
                }
            }
            view.insertText("終\n", replacementRange: unset)
            #expect(!view.hasMarkedText())
            #expect(view.markedLines == nil)
            #expect(untracked)
            let committed = system.text
            #expect(committed == beforeCommit.replacingOccurrences(of: "次\n", with: "終\n"))
            #expect(system.lineIndex == EditorLineIndex(text: committed as NSString))
            try #require(system.undoManager.canUndo)
            system.undoManager.undo()
            #expect(system.lineIndex == EditorLineIndex(text: system.text as NSString))
            try #require(system.undoManager.canRedo)
            system.undoManager.redo()
            #expect(system.text.utf8.elementsEqual(committed.utf8))
            #expect(system.lineIndex == EditorLineIndex(text: system.text as NSString))
        }
    }

    @Test func aSingleNativeMarkDoesNotIncludeTheUnchangedDocument() throws {
        let heading = "## " + String(repeating: "a", count: 32768) + "\n\n"
        let source = heading + String(repeating: "a short paragraph\n\n", count: 53500)
        try mounted(source) { system, view in
            system.selectedRange = NSRange(location: 3, length: 0)
            view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: unset)
            let lines = system.presentedLines
            let mark = try #require(lines.mark)
            #expect(mark.span.count < 64)
            #expect(lines.numberStarting(at: heading.utf16.count + 1) == 3)
            #expect(lines.numberStarting(at: lines.utf16Length) == system.lineIndex.lineCount)
            view.cancelComposition()
            #expect(view.markedLines == nil)
            #expect(system.text.utf8.elementsEqual(source.utf8))
        }
    }

    @Test func replacingTheDocumentDiscardsAnUncommittedSelectionOfTheSameLength() throws {
        try mounted("one\ntwo\n") { system, view in
            system.selectedRange = NSRange(location: 0, length: 4)
            view.setMarkedText("a\nbc", selectedRange: NSRange(location: 3, length: 0), replacementRange: unset)
            try verifyActive(system)
            let newSource = "1234\nabc"
            system.setText(newSource)
            #expect(view.markedLines == nil)
            #expect(system.presentedLines.mark == nil)
            #expect(system.lineIndex == EditorLineIndex(text: newSource as NSString))
            #expect(system.text == newSource)
            #expect(!system.undoManager.canUndo)
        }
    }
}

@MainActor
struct EditorMarkedGutterDrawingTests {
    private let drawing = GutterDrawing()

    @Test func aHeldAccentKeepsTheNumberTwoOnTheBlankLine() throws {
        let source = "## Section 00000\n\nParagraph 00000\n\n## Section 00001"
        let system = EditingAssistIntegrationSupport.makeSystem(text: source)
        let (window, gutter) = drawing.mount(system)
        defer { window.orderOut(nil) }
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        defer { withExtendedLifetime(coordinator) {} }
        let view = system.textView
        try #require(window.makeFirstResponder(view))
        system.selectedRange = NSRange(location: 3, length: 0)
        let ordinaryTwo = try drawing.secondNumber(gutter, system: system)
        try #require(drawing.widestStrokePosition(ordinaryTwo) > 0.6)
        let unset = NSRange(location: NSNotFound, length: 0)
        view.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: unset)
        try #require(view.hasMarkedText())
        try #require(system.text == "## ´Section 00000\n\nParagraph 00000\n\n## Section 00001")
        let during = try drawing.secondNumber(gutter, system: system)
        #expect(during.rows == ordinaryTwo.rows, "The blank line must still be numbered 2 during composition")
        view.insertText("é", replacementRange: unset)
        #expect(!view.hasMarkedText())
        #expect(system.text == "## éSection 00000\n\nParagraph 00000\n\n## Section 00001")
        let after = try drawing.secondNumber(gutter, system: system)
        #expect(after.rows == ordinaryTwo.rows)
    }

    @Test func aMarkedLineBreakAtTheEndResizesTheRulerAndKeepsTheLastRowVisible() throws {
        let source = String(repeating: "row\n", count: 98) + "last"
        var settings = EditorConfiguration.default
        settings.scrollsPastEnd = false
        let system = EditingAssistIntegrationSupport.makeSystem(text: source, configuration: settings)
        let (window, gutter) = drawing.mount(system)
        defer { window.orderOut(nil) }
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        defer { withExtendedLifetime(coordinator) {} }
        let view = try #require(system.textView as? EditorTextView)
        try #require(window.makeFirstResponder(view))
        system.selectedRange = NSRange(location: source.utf16.count, length: 0)
        let unset = NSRange(location: NSNotFound, length: 0)
        let initial = gutter.ruleThickness
        for input in ["x", "\n"] {
            view.setMarkedText(input, selectedRange: NSRange(location: 1, length: 0), replacementRange: unset)
            try #require(view.hasMarkedText())
            system.syncFrameHeightToContent()
            view.scrollRangeToVisible(view.selectedRange())
            window.contentView?.layoutSubtreeIfNeeded()
        }
        #expect(gutter.ruleThickness > initial)
        #expect(system.currentLogicalLine == 100)
        #expect(system.visibleEmptyRowExtent == nil)
        var last: [CGFloat] = []
        system.enumerateVisibleLineFragments { offset, baseline in
            if offset == source.utf16.count + 1 {
                last.append(baseline + view.textContainerInset.height)
            }
        }
        #expect(last.count == 1)
        if let baseline = last.first {
            #expect(baseline > view.visibleRect.minY && baseline < view.visibleRect.maxY)
        }
        view.cancelComposition()
        #expect(system.text == source)
        #expect(gutter.ruleThickness == initial)
        #expect(system.currentLogicalLine == 99)
    }
}
