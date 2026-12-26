import EditorCore
import FileCore
import Foundation
import JSONSupport

/// Capture the exact document and editor immediately. Only the immutable
/// snapshot goes to the formatter. Closing a tab must not keep its editor alive.
@MainActor
enum JSONFormattingCommand {
    typealias Target = (document: FileCore.FileDocument, editor: EditorTextSystem)

    @discardableResult
    static func start(
        sortKeys: Bool,
        format: @escaping @Sendable (JSONFormattingBaseline) async -> JSONFormatOutcome = { baseline in
            await Task.detached(priority: .userInitiated) {
                JSONFormatter.format(baseline.text, options: baseline.options)
            }.value
        },
        current: @escaping @MainActor () -> Target?
    ) -> Task<Bool, Never>? {
        guard let target = current(), target.editor.canApplyCommandEdit,
              target.document.text.isExactlyEqual(to: target.editor.text) else { return nil }
        let documentID = target.document.id
        let epoch = target.document.recoveryEpoch
        let baseline = JSONFormattingBaseline(
            text: target.document.text,
            documentGeneration: target.document.mutationGeneration,
            editorContentRevision: target.editor.contentRevision,
            options: JSONFormatOptions(sortKeys: sortKeys)
        )
        return Task { [weak editor = target.editor] in
            let outcome = await format(baseline)
            guard !Task.isCancelled, let editor, let active = current(),
                  active.editor === editor, editor.canApplyCommandEdit,
                  active.document.id.isExactlyEqual(to: documentID),
                  active.document.recoveryEpoch == epoch,
                  active.document.text.isExactlyEqual(to: editor.text),
                  baseline.accepts(
                      text: editor.text,
                      documentGeneration: active.document.mutationGeneration,
                      editorContentRevision: editor.contentRevision
                  ),
                  case let .formatted(formattedText) = outcome else { return false }
            guard !formattedText.isExactlyEqual(to: baseline.text) else { return true }
            editor.applyDocumentReplacement(
                formattedText,
                undoActionName: sortKeys ? String(localized: "Format JSON with Sorted Keys") :
                    String(localized: "Format JSON")
            )
            return true
        }
    }
}
