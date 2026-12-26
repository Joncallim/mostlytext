import EditorCore
import FileCore
import Foundation
import Preview
import Workspace

extension WindowCoordinator {
    /// Applies a workspace-owned preview layout to the key document.
    func setPreviewLayout(_ layout: PreviewLayoutMode) {
        guard let keyModel,
              let activeTabID = keyModel.tabStore.activeTabID
        else { return }
        if !layout.showsEditor,
           let owner = controllers.first(where: { $0.model === keyModel }) {
            (owner.window as? DocumentWindow)?.newDocumentFocus = nil
        }
        keyModel.tabStore.setPreviewLayout(layout, for: activeTabID)
        scheduleSaveSession()
    }

    func applyReadingPosition(
        _ tab: WorkspaceTab, to textSystem: EditorTextSystem, in controller: WindowController
    ) {
        if let cursorPosition = tab.cursorPosition {
            let length = tab.selectionLength ?? 0
            textSystem.selectedRange = NSRange(location: cursorPosition, length: length)
        }
        if let scrollOffset = tab.scrollOffset {
            if scrollOffset > 0, PreviewRouter.previewKind(for: tab.document.format) == .markdown {
                controller.markdownPreviewNavigation.restoringTabID = tab.id
            }
            let layout = tab.previewLayout ?? DocumentEditorSplitView
                .defaultPreviewLayout(from: appSettings.previewExport)
            if layout.showsEditor {
                restoreEditorPosition(tab, in: textSystem)
            }
            // The selected tab may already be mounted at a provisional
            // height. Its pixel fallback needs the same measured frame.
            if layout.showsEditor, scrollOffset > 0, !textSystem.isRestoringReadingPosition {
                textSystem.restoreReadingPosition(EditorViewportSnapshot(
                    selectedRange: textSystem.selectedRange, scrollOffset: CGFloat(scrollOffset)
                ))
            } else if !textSystem.isRestoringReadingPosition {
                textSystem.scrollOffset = CGFloat(scrollOffset)
            }
        }
        if isReadingMarkdownPreview(tab), let position = previewReadingPositions[tab.id],
           position.recoveryEpoch == tab.document.recoveryEpoch {
            controller.markdownPreviewNavigation.stage(position, for: tab.id, editor: textSystem)
        }
    }

    func isReadingMarkdownPreview(_ tab: WorkspaceTab) -> Bool {
        let layout = tab.previewLayout ?? DocumentEditorSplitView.defaultPreviewLayout(from: appSettings.previewExport)
        return layout == .previewOnly && PreviewRouter.previewKind(for: tab.document.format) == .markdown
    }

    func saveReadingPositions(_ positions: [UUID: PreviewReadingPosition]) {
        guard positions != previewReadingPositions else { return }
        workspaceStateStore.previewReadingPositions = positions
        previewReadingPositions = positions
    }

    /// Reading positions confer no authority to restore a tab. Carry only
    /// records that still belong to this publication, including clean files
    /// waiting behind Welcome.
    func readingPositions(
        in windows: [WindowController], pending: [TabRecord]
    ) -> [UUID: PreviewReadingPosition] {
        var positions: [UUID: PreviewReadingPosition] = [:]
        for record in pending {
            if let hint = previewReadingPositions[record.id], hint.recoveryEpoch == record.documentRecoveryEpoch {
                positions[record.id] = hint
            }
        }
        for window in windows {
            guard let tab = window.model.tabStore.activeTab, isReadingMarkdownPreview(tab) else { continue }
            positions[tab.id] = window.readingPosition(in: tab)
        }
        return positions
    }
}

private extension WindowController {
    func readingPosition(in tab: WorkspaceTab) -> PreviewReadingPosition? {
        let identity = tab.id.uuidString
        let navigation = markdownPreviewNavigation
        guard let editor = editorStore.existingSystem(for: identity) else { return nil }
        guard let mounted = navigation.mounted, mounted.tabID == tab.id,
              let line = mounted.scroll.lastVisibleSourceLine else {
            return navigation.pendingPosition(for: tab.id, editor: editor)
        }
        guard let session = parseStore.existingSession(for: identity),
              let parsed = session.document, let source = session.publishedText,
              line > 0, line <= parsed.sourceMap.lineCount,
              let frame = navigation.displayedFrame,
              frame == PreviewResourceParsedFrame(parserIdentity: session.identity, document: parsed),
              tab.document.text.isExactlyEqual(to: source),
              navigation.matchesHiddenEditor(editor, frame: frame, source: source)
        else { return nil }
        return PreviewReadingPosition(
            recoveryEpoch: tab.document.recoveryEpoch, sourceSHA256: frame.sourceSHA256, line: line
        )
    }
}
