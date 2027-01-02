import EditorCore
import FileCore
import Preview
import SwiftUI
import Workspace

/// The current Markdown Preview's source navigation, shared with window commands.
@MainActor
final class MarkdownPreviewNavigation {
    var mounted: (tabID: UUID, scroll: ScrollSyncController)? {
        didSet {
            if mounted?.scroll !== oldValue?.scroll || mounted?.tabID != oldValue?.tabID {
                displayedFrame = nil
                detachedJump = nil
            }
        }
    }

    var displayedFrame: PreviewResourceParsedFrame?
    weak var editorFollowingPreview: EditorTextSystem?

    private struct DetachedJump {
        weak var editor: EditorTextSystem?
        let revision: UInt64
        let selection: NSRange
        let activeRevision: UInt
        let frame: PreviewResourceParsedFrame
        let line: Int
        let start: Int
    }

    private var detachedJump: DetachedJump?

    func cancelDetachedJump() {
        detachedJump = nil
    }

    func jumpWhileDetached(to line: Int, start: Int, editor: EditorTextSystem, model: WorkspaceModel) {
        guard let mounted, let displayedFrame else { return }
        detachedJump = DetachedJump(
            editor: editor, revision: editor.contentRevision, selection: editor.selectedRange,
            activeRevision: model.tabStore.activeIdentityRevision, frame: displayedFrame, line: line, start: start
        )
        mounted.scroll.jump(toLine: line)
    }

    /// At the end of a file the editor can fit more lines than Preview.
    /// Its first report on return to Split then describes the top of the
    /// last page. Sending that line back can hide the requested heading.
    func keepsJumpAtBottom(
        topLine: Int, editor: EditorTextSystem, model: WorkspaceModel, scroll: ScrollSyncController
    ) -> Bool {
        guard let jump = detachedJump else { return false }
        detachedJump = nil
        guard topLine < jump.line, jump.editor === editor, let clip = editor.textView.enclosingScrollView?.contentView,
              let window = clip.window else { return false }
        let bounds = clip.bounds
        let limit = clip.constrainBoundsRect(bounds.offsetBy(dx: 0, dy: bounds.height)).minY
        // At EOF the caret can be one past the last character. Check
        // the paragraph itself, then recheck the clip after TextKit layout.
        guard !bounds.isEmpty, abs(bounds.minY - limit) <= 1 / window.backingScaleFactor,
              editor.visibleUTF16Range?.contains(jump.start) == true,
              editor.textView.enclosingScrollView?.contentView === clip, clip.window === window,
              clip.bounds == bounds, editor.canApplyCommandEdit, !editor.isRestoringReadingPosition
        else { return false }
        return mounted?.scroll === scroll && mounted?.tabID == model.tabStore.activeTabID
            && model.tabStore.activeIdentityRevision == jump.activeRevision && displayedFrame == jump.frame
            && editor.contentRevision == jump.revision && editor.selectedRange == jump.selection
            && scroll.lastVisibleSourceLine == jump.line && scroll.targetSourceLine == nil
    }

    private weak var restoringEditor: EditorTextSystem?
    private struct PendingPosition {
        let position: PreviewReadingPosition
        let revision: UInt64
        let selection: NSRange
    }

    private var pending: PendingPosition?

    func stage(_ position: PreviewReadingPosition, for tabID: UUID, editor: EditorTextSystem) {
        restoringTabID = tabID
        restoringEditor = editor
        pending = PendingPosition(position: position, revision: editor.contentRevision, selection: editor.selectedRange)
    }

    func pendingPosition(for tabID: UUID, editor: EditorTextSystem) -> PreviewReadingPosition? {
        guard restoringTabID == tabID, editor === restoringEditor, let pending,
              pending.revision == editor.contentRevision, pending.selection == editor.selectedRange
        else { return nil }
        return pending.position
    }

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
            pending = nil
            restoringTabID = nil
        }
    }
}

extension EnvironmentValues {
    @Entry var markdownPreviewNavigation: MarkdownPreviewNavigation?
}
