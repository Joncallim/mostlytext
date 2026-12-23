import Foundation

// MARK: - Markup commands

extension MarkdownEditingAssistEngine {
    static func commandOutcome(
        command: MarkdownEditingCommand,
        text: NSString,
        selection: NSRange
    ) -> EditingAssistOutcome {
        guard EditorLineTransforms.containsWholeBreaks(selection, in: text) else { return .passthrough }
        switch command {
        case .bold:
            return toggleInline(
                delimiter: "**",
                text: text,
                selection: selection,
                undoActionName: String(localized: "Bold", bundle: .module)
            )
        case .italic:
            return toggleItalic(text: text, selection: selection)
        case .inlineCode:
            return toggleInline(
                delimiter: "`",
                text: text,
                selection: selection,
                undoActionName: String(localized: "Inline Code", bundle: .module)
            )
        case let .heading(level):
            guard (1 ... 6).contains(level) else { return .passthrough }
            return headingOutcome(level: level, text: text, selection: selection)
        case .paragraph:
            return headingOutcome(level: 0, text: text, selection: selection)
        }
    }

    private static func toggleInline(
        delimiter: String,
        text: NSString,
        selection: NSRange,
        undoActionName: String
    ) -> EditingAssistOutcome {
        let content = text.substring(with: selection)
        if selection.length == 0 {
            return .edit(EditingAssistEdit(
                replacementRange: selection,
                replacementString: delimiter + delimiter,
                resultingSelection: NSRange(location: selection.location + delimiter.utf16.count, length: 0),
                undoActionName: undoActionName
            ))
        }
        if isSurrounded(selection: selection, by: delimiter, in: text) {
            let stripRange = NSRange(
                location: selection.location - delimiter.utf16.count,
                length: selection.length + delimiter.utf16.count * 2
            )
            let change = TextReplacement(range: stripRange, replacementText: content)
            guard !EditorLineTransforms.createsCRLFPair([change], in: text) else { return .passthrough }
            return .edit(EditingAssistEdit(
                replacementRange: stripRange,
                replacementString: content,
                resultingSelection: NSRange(location: stripRange.location, length: selection.length),
                undoActionName: undoActionName
            ))
        }
        return .edit(EditingAssistEdit(
            replacementRange: selection,
            replacementString: delimiter + content + delimiter,
            resultingSelection: NSRange(location: selection.location + delimiter.utf16.count, length: selection.length),
            undoActionName: undoActionName
        ))
    }

    /// Italic toggle preserves the legacy emphasis ambiguity rule:
    /// `***selection***` counts as surrounded by a single outer `*`, while
    /// `**selection**` alone does not count as single-star italic markup.
    private static func toggleItalic(text: NSString, selection: NSRange) -> EditingAssistOutcome {
        let content = text.substring(with: selection)
        if selection.length == 0 {
            return .edit(EditingAssistEdit(
                replacementRange: selection,
                replacementString: "**",
                resultingSelection: NSRange(location: selection.location + 1, length: 0),
                undoActionName: String(localized: "Italic", bundle: .module)
            ))
        }
        let isTripleSurrounded = isSurrounded(selection: selection, by: "***", in: text)
        let isSingleSurrounded = isSurrounded(selection: selection, by: "*", in: text)
            && !isSurrounded(selection: selection, by: "**", in: text)
        if isTripleSurrounded || isSingleSurrounded {
            let stripRange = NSRange(location: selection.location - 1, length: selection.length + 2)
            let change = TextReplacement(range: stripRange, replacementText: content)
            guard !EditorLineTransforms.createsCRLFPair([change], in: text) else { return .passthrough }
            return .edit(EditingAssistEdit(
                replacementRange: stripRange,
                replacementString: content,
                resultingSelection: NSRange(location: stripRange.location, length: selection.length),
                undoActionName: String(localized: "Italic", bundle: .module)
            ))
        }
        return .edit(EditingAssistEdit(
            replacementRange: selection,
            replacementString: "*" + content + "*",
            resultingSelection: NSRange(location: selection.location + 1, length: selection.length),
            undoActionName: String(localized: "Italic", bundle: .module)
        ))
    }

    private static func isSurrounded(selection: NSRange, by delimiter: String, in text: NSString) -> Bool {
        let length = delimiter.utf16.count
        guard selection.location >= length,
              selection.location + selection.length + length <= text.length
        else { return false }
        let prefix = text.substring(with: NSRange(location: selection.location - length, length: length))
        let suffix = text.substring(with: NSRange(location: selection.location + selection.length, length: length))
        return prefix == delimiter && suffix == delimiter
    }

    /// Heading 1...6 / Paragraph over every logical line touched by the
    /// selection. Strips one existing ATX prefix, then applies the new level
    /// (Paragraph = no prefix). One replacement over the affected line range.
    private static func headingOutcome(level: Int, text: NSString, selection: NSRange) -> EditingAssistOutcome {
        let range = selectedLineRange(text: text, selection: selection)
        let content = text.substring(with: range)
        let (pieces, separators) = EditorLineTransforms.logicalLines(of: content)
        let hasSyntheticTrailing = pieces.count > 1 && pieces.last == ""
        let realCount = pieces.count - (hasSyntheticTrailing ? 1 : 0)
        let realLines = Array(pieces.prefix(realCount))

        let prefix = level > 0 ? String(repeating: "#", count: level) + " " : ""
        let action = level > 0 ? String(localized: "Heading", bundle: .module)
            : String(localized: "Paragraph", bundle: .module)
        if realLines.count == 1, isBlankLine(realLines[0]) {
            guard level > 0 else { return .handledNoChange }
            // Replace only the blank content. Keep its original separator, including a
            // selected CRLF pair, outside the edit and place the caret after the prefix.
            let end = lineContentEnd(of: range.location, in: text)
            return .edit(EditingAssistEdit(
                replacementRange: NSRange(location: range.location, length: end - range.location),
                replacementString: prefix,
                resultingSelection: NSRange(location: range.location + prefix.utf16.count, length: 0),
                undoActionName: action
            ))
        }

        let newLines = realLines.map { line in
            isBlankLine(line) ? line : prefix + strippedATXPrefix(line)
        }
        let deltas = zip(realLines, newLines).map { $1.utf16.count - $0.utf16.count }
        let newContent = EditorLineTransforms.joinLogicalLines(
            hasSyntheticTrailing ? newLines + [""] : newLines,
            separators: separators
        )

        if level == 0 {
            let change = TextReplacement(range: range, replacementText: newContent)
            // Decline the command for all selections if removing the heading joins two lines.
            if EditorLineTransforms.mergesLineBreaks([change], in: text) {
                return .passthrough
            }
        }

        let selectionRange = absoluteRemappedSelection(
            original: selection,
            rangeLocation: range.location,
            lineLengths: realLines.map(\.utf16.count),
            deltas: deltas,
            newLength: newContent.utf16.count
        )

        return .edit(EditingAssistEdit(
            replacementRange: range,
            replacementString: newContent,
            resultingSelection: selectionRange,
            undoActionName: action
        ))
    }

    private static func isBlankLine(_ line: String) -> Bool {
        line.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) == nil
    }

    /// Removes one existing ATX heading prefix (`#` 1...6 followed by at least
    /// one space/tab). Returns the line unchanged when no prefix is present.
    private static func strippedATXPrefix(_ line: String) -> String {
        let scalars = line.unicodeScalars
        let hashes = scalars.prefix(6).prefix { $0 == "#" }
        guard !hashes.isEmpty else { return line }
        let tail = scalars.dropFirst(hashes.count)
        guard tail.first == " " || tail.first == "\t" else { return line }
        return String(tail.dropFirst())
    }
}
