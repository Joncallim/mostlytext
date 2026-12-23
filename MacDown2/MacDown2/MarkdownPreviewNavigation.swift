import EditorCore
import FileCore
import Preview
import SwiftUI

/// The current Markdown Preview's source navigation, shared with window commands.
@MainActor
final class MarkdownPreviewNavigation {
    var mounted: (tabID: UUID, scroll: ScrollSyncController)?

    private weak var checkedEditor: EditorTextSystem?
    private var checkedRevision: UInt64?
    private var checkedFrame: PreviewResourceParsedFrame?

    /// Avoid bridging the text storage again for every wheel event.
    /// A replacement editor, edit or new parser frame requires a fresh
    /// exact comparison, including same-length edits.
    func matchesHiddenEditor(
        _ editor: EditorTextSystem, frame: PreviewResourceParsedFrame, source: String
    ) -> Bool {
        guard !editor.textView.hasMarkedText() else { return false }
        if checkedEditor === editor, checkedRevision == editor.contentRevision, checkedFrame == frame {
            return true
        }
        guard editor.text.isExactlyEqual(to: source) else { return false }
        checkedEditor = editor
        checkedRevision = editor.contentRevision
        checkedFrame = frame
        return true
    }

    /// Only restored Markdown tabs with a saved offset need this handoff.
    /// Layout, attachment and parsing can finish in any order. Coalesce
    /// callbacks for the same mount outside SwiftUI's layout transaction.
    var restoringTabID: UUID?
    private weak var scheduled: ScrollSyncController?

    func alignWhenReady(tabID: UUID, scroll: ScrollSyncController, attempt: @escaping @MainActor () -> Bool) {
        guard restoringTabID == tabID, mounted?.scroll === scroll, scheduled !== scroll else { return }
        scheduled = scroll
        Task { @MainActor [weak self] in
            guard let self, scheduled === scroll else { return }
            defer { scheduled = nil }
            guard restoringTabID == tabID, mounted?.tabID == tabID, mounted?.scroll === scroll, attempt()
            else { return }
            restoringTabID = nil
        }
    }
}

extension EnvironmentValues {
    @Entry var markdownPreviewNavigation: MarkdownPreviewNavigation?
}
