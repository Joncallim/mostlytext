@testable import EditorCore
import Foundation
import Testing

/// In a document that mixes `\r` and `\n`, removing or reordering text can put a lone `\r` directly in front of
/// an unrelated `\n`; the next parse reads that as ONE CRLF, so a line vanishes and terminators are rewritten
/// (invariant 5). Move, Sort, Dedupe, Duplicate, Delete and Join already declined such edits; these did not.
struct MixedTerminatorFusionTests {
    private func transaction(
        _ text: String,
        selecting range: NSRange,
        _ build: (NSString, EditorLineIndex, EditorSelectionSet) -> EditorEditTransaction?
    ) -> EditorEditTransaction? {
        let nsText = text as NSString
        return build(nsText, EditorLineIndex(text: nsText), EditorSelectionSet(single: range))
    }

    @Test func trimTrailingWhitespaceDeclinesWhenItWouldFuseCRAndLF() {
        let text = "a\r \na"

        let result = transaction(text, selecting: NSRange(location: 0, length: 0)) {
            EditorTextTransforms.trimTrailingWhitespaceTransaction(text: $0, lineIndex: $1, selection: $2)
        }

        #expect(result == nil)
    }

    @Test func trimStillWorksWhenNoPairWouldForm() {
        let text = "a \r\nb\t\nc"

        let result = transaction(text, selecting: NSRange(location: 0, length: 0)) {
            EditorTextTransforms.trimTrailingWhitespaceTransaction(text: $0, lineIndex: $1, selection: $2)
        }

        #expect(LineTransformTestSupport.applied(result, to: text)?.text == "a\r\nb\nc")
    }

    @Test func decreaseIndentDeclinesWhenItWouldFuseCRAndLF() {
        let text = "a\r \n  x\nb"

        let result = transaction(text, selecting: NSRange(location: 2, length: 0)) {
            EditorTextTransforms.indentTransaction(text: $0, lineIndex: $1, selection: $2, width: 4, decrease: true)
        }

        #expect(result == nil)
    }

    @Test func moveLineUpDeclinesWhenTheSwapWouldFuseCRAndLFInsideTheReplacement() {
        let text = "x\nb\r\ry"

        let result = transaction(
            text,
            selecting: NSRange(location: 2, length: 3),
            EditorLineTransforms.moveLinesUpTransaction
        )

        #expect(result == nil)
    }

    @Test func aWholeSelectionCannotMergeTwoLineBreaksDuringUnindent() {
        let text = "a\r \nb"
        let all = NSRange(location: 0, length: text.utf16.count)
        let result = transaction(text, selecting: all) {
            EditorTextTransforms.indentTransaction(text: $0, lineIndex: $1, selection: $2, width: 4, decrease: true)
        }

        #expect(result == nil)
    }

    @Test(arguments: [" ", "\t"])
    func shiftTabCannotMergeLineBreaksAroundACaretOrInsideASelection(_ padding: String) {
        let text = "a\r\(padding)\nb"
        let all = NSRange(location: 0, length: text.utf16.count)
        let caret = NSRange(location: 3, length: 0)
        for range in [all, caret, NSRange(location: 2, length: 1)] {
            let outcome = EditingAssistTestSupport.outcome(for: .insertBacktab, in: text, selection: range)
            #expect(outcome == .handledNoChange)
        }
    }

    @Test func removingCommentPrefixesCannotMergeTwoLineBreaks() {
        let text = "// a\r//\n// b"
        let result = transaction(text, selecting: NSRange(location: 0, length: text.utf16.count)) {
            EditorCommentToggle.toggleCommentTransaction(
                text: $0,
                lineIndex: $1,
                selection: $2,
                isMarkdownFormat: false,
                profile: LanguageEditingProfileRegistry.profile(for: "swift")
            )
        }

        #expect(result == nil)
    }

    @Test func changingAnEmptyHeadingToAParagraphCannotMergeLineBreaks() {
        let text = "a\r# \nb"
        for range in [NSRange(location: 0, length: text.utf16.count), NSRange(location: 4, length: 0)] {
            let outcome = MarkdownEditingAssistEngine.commandOutcome(
                command: .paragraph,
                text: text as NSString,
                selection: range
            )
            #expect(outcome == .passthrough)
        }
    }

    @Test func removingIndentationPreservesALeadingCombiningMark() {
        let original = "\u{0301}x\r\n\u{0300}y"
        let indented = "    \u{0301}x\r\n    \u{0300}y"
        let all = NSRange(location: 0, length: indented.utf16.count)
        let result = transaction(indented, selecting: all) {
            EditorTextTransforms.indentTransaction(text: $0, lineIndex: $1, selection: $2, width: 4, decrease: true)
        }
        let edited = LineTransformTestSupport.applied(result, to: indented)
        #expect(edited?.text.utf8.elementsEqual(original.utf8) == true)
        let outcome = EditingAssistTestSupport.outcome(for: .insertBacktab, in: indented, selection: all)
        guard case let .edit(edit) = outcome else {
            Issue.record("Expected Shift-Tab to remove both indent prefixes")
            return
        }
        #expect(edit.replacementString.utf8.elementsEqual(original.utf8))
    }

    @Test func anExistingCRLFStaysIntactWhenRemovingTheWholeMiddlePrefix() throws {
        for text in ["a\r \r\nb", "a\r\n \nb", "a\n \rb"] {
            let all = NSRange(location: 0, length: text.utf16.count)
            let result = transaction(text, selecting: all) {
                EditorTextTransforms.indentTransaction(text: $0, lineIndex: $1, selection: $2, width: 4, decrease: true)
            }
            let applied = try #require(LineTransformTestSupport.applied(result, to: text))
            let expected = text.replacingOccurrences(of: " ", with: "")
            #expect(applied.text.utf8.elementsEqual(expected.utf8))
            let outcome = EditingAssistTestSupport.outcome(for: .insertBacktab, in: text, selection: all)
            guard case let .edit(edit) = outcome else {
                Issue.record("Expected an unambiguous unindent")
                continue
            }
            #expect(edit.replacementString.utf8.elementsEqual(expected.utf8))
        }
    }

    @Test func oneUnsafeSelectionDeclinesTheWholeCommand() {
        let text = "    keep\nskip\na\r \nb" as NSString
        let selection = EditorSelectionSet(
            ranges: [NSRange(location: 0, length: 0), text.range(of: "a\r \nb")], primaryIndex: 1
        )
        let result = EditorTextTransforms.indentTransaction(
            text: text, lineIndex: EditorLineIndex(text: text), selection: selection, width: 4, decrease: true
        )
        #expect(result == nil)
    }

    @Test func turningABlankCRLFLineIntoAHeadingPreservesTheFullSeparator() {
        let text = "a\n\r\nb"
        let outcome = MarkdownEditingAssistEngine.commandOutcome(
            command: .heading(level: 2), text: text as NSString, selection: NSRange(location: 2, length: 2)
        )
        guard case let .edit(edit) = outcome else {
            Issue.record("Expected a heading")
            return
        }
        let output = (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
        #expect(output.utf8.elementsEqual("a\n## \r\nb".utf8))
        #expect(edit.resultingSelection == NSRange(location: 5, length: 0))
    }

    @Test func removingAnATXMarkerPreservesALeadingCombiningMark() {
        let text = "# \u{0301}x"
        let outcome = MarkdownEditingAssistEngine.commandOutcome(
            command: .paragraph, text: text as NSString, selection: NSRange(location: 0, length: text.utf16.count)
        )
        guard case let .edit(edit) = outcome else {
            Issue.record("Expected a paragraph")
            return
        }
        #expect(edit.replacementString.utf8.elementsEqual("\u{0301}x".utf8))
    }
}
