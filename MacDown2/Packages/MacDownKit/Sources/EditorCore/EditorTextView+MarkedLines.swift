import AppKit

extension EditorTextSystem {
    var presentedLines: EditorPresentedLines {
        guard let mark = (textView as? EditorTextView)?.markedLines,
              textView.hasMarkedText(), textView.textStorage?.length == mark.length,
              lineIndex.utf16Length == mark.length - mark.shift else { return EditorPresentedLines(lineIndex) }
        return EditorPresentedLines(lineIndex, mark: mark)
    }
}

extension EditorTextView {
    /// Capture only positions during storage callbacks. The lengths of the
    /// unchanged prefix and suffix survive repeated edits in different
    /// coordinate spaces, including explicit replacements outside the mark.
    @MainActor
    private final class ChangedSpan {
        var prefix: Int
        var suffix: Int

        init(previous: EditorPresentedLines.Mark?, length: Int) {
            prefix = previous?.span.lowerBound ?? length
            suffix = previous.map { $0.length - $0.span.upperBound } ?? length
        }

        func include(_ range: NSRange, length: Int) {
            guard (0 ... length).contains(range.location),
                  (0 ... length - range.location).contains(range.length) else { return }
            prefix = min(prefix, range.location)
            suffix = min(suffix, length - NSMaxRange(range))
        }

        func span(length: Int, oldLength: Int) -> Range<Int> {
            let shared = min(length, oldLength)
            let start = min(prefix, shared)
            let end = length - min(suffix, shared - start)
            return start ..< end
        }
    }

    func trackMarkedLines(_ operation: () -> Void) {
        guard !trackingMarkedLines, let system = owningSystem, let storage = textStorage else {
            operation()
            return
        }
        trackingMarkedLines = true
        let generation = markedStorageGeneration
        let change = ChangedSpan(previous: markedLines, length: storage.length)
        // After attribute fixing a one-character edit may include the
        // whole paragraph. Only read the character span before that pass.
        let token = NotificationCenter.default.addObserver(
            forName: NSTextStorage.willProcessEditingNotification, object: storage, queue: nil
        ) { [weak self] _ in
            // This observer runs synchronously on our main-thread storage.
            MainActor.assumeIsolated {
                guard let text = self?.textStorage, text.editedMask.contains(.editedCharacters) else { return }
                change.include(text.editedRange, length: text.length)
            }
        }
        operation()
        NotificationCenter.default.removeObserver(token)
        trackingMarkedLines = false
        guard generation == markedStorageGeneration, owningSystem === system, textStorage === storage else { return }
        let previous = markedLines
        if hasMarkedText() {
            change.include(markedRange(), length: storage.length)
            let span = change.span(length: storage.length, oldLength: system.lineIndex.utf16Length)
            markedLines = .init(index: system.lineIndex, text: storage.mutableString, span: span)
        } else {
            markedLines = nil
        }
        if previous?.lineDelta != markedLines?.lineDelta {
            (enclosingScrollView?.verticalRulerView as? EditorGutterView)?.updateThickness()
        }
        system.invalidateCurrentLinePresentation()
    }
}
