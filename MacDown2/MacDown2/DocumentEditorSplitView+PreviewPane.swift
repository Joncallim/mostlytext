import AppKit
import AppSettings
import EditorCore
import FileCore
import MarkdownEngine
import OutlineUI
import Preview
import SwiftUI
import Themes

extension DocumentEditorSplitView {
    /// Read the live, clamped viewport. A saved pixel offset or a caret
    /// need not identify the top visible line in this window.
    func alignRestoredPreview() {
        guard let navigation = markdownPreviewNavigation, navigation.mounted?.tabID == tab.id,
              navigation.mounted?.scroll === scrollController else { return }
        navigation.displayedFrame = previewDisplayCache.frame
        navigation.alignWhenReady(tabID: tab.id, scroll: scrollController) {
            guard let live = model.tabStore.activeTab, live.id == tab.id,
                  PreviewRouter.previewKind(for: live.document.format) == .markdown,
                  let editor = editorStore.existingSystem(for: identity),
                  let session = parseStore.existingSession(for: identity),
                  let parsed = session.document, let source = session.publishedText,
                  let frame = previewDisplayCache.frame,
                  frame == PreviewResourceParsedFrame(parserIdentity: session.identity, document: parsed),
                  live.document.text.isExactlyEqual(to: source)
            else { return false }
            switch live.previewLayout ?? Self.defaultPreviewLayout(from: appSettings?.previewExport) {
            case .split:
                guard !editor.isRestoringReadingPosition, editor.textView.window != nil, editor.canApplyCommandEdit,
                      let offset = editor.viewportSnapshot().topVisibleUTF16Offset,
                      editor.text.isExactlyEqual(to: source) else { return false }
                scrollController.restoreInitialEditorLine(parsed.sourceMap.line(atUTF16Offset: offset))
            case .previewOnly:
                // A pixel fallback can still align a later split. Only a
                // matching hint may navigate before the editor is visible.
                guard let hint = navigation.pendingPosition(for: live.id, editor: editor) else { return false }
                guard scrollController.acceptsInitialPosition,
                      hint.recoveryEpoch == live.document.recoveryEpoch, hint.sourceSHA256 == frame.sourceSHA256,
                      hint.line > 0, hint.line <= parsed.sourceMap.lineCount,
                      navigation.matchesHiddenEditor(editor, frame: frame, source: source)
                else { return true }
                rememberPreviewLine(hint.line, in: editor)
                scrollController.restoreInitialPreviewLine(hint.line)
            case .editorOnly:
                return false
            }
            return true
        }
    }

    /// AppKit can center the requested line. Its synchronous report of
    /// the actual top paragraph is useful for Outline, but sending it
    /// back to Preview would make the two panes scroll each other.
    func revealPreviewLine(_ range: NSRange, in editor: EditorTextSystem) {
        let navigation = markdownPreviewNavigation
        navigation?.cancelDetachedJump()
        let previous = navigation?.editorFollowingPreview
        navigation?.editorFollowingPreview = editor
        defer { navigation?.editorFollowingPreview = previous }
        editor.scrollToVisible(utf16Range: range)
    }

    /// An options reparse may be busy while the displayed text is still
    /// current. Only the actual frame, document and text system can say.
    func rememberPreviewLine(_ line: Int, in editor: EditorTextSystem) {
        guard let live = model.tabStore.activeTab, live.id == tab.id,
              (live.previewLayout ?? Self.defaultPreviewLayout(from: appSettings?.previewExport)) == .previewOnly,
              PreviewRouter.previewKind(for: live.document.format) == .markdown,
              let navigation = markdownPreviewNavigation,
              navigation.mounted?.tabID == tab.id, navigation.mounted?.scroll === scrollController,
              let session = parseStore.existingSession(for: identity),
              let parsed = session.document, let source = session.publishedText,
              let frame = previewDisplayCache.frame,
              frame == PreviewResourceParsedFrame(parserIdentity: session.identity, document: parsed),
              live.document.text.isExactlyEqual(to: source),
              navigation.matchesHiddenEditor(editor, frame: frame, source: source)
        else { return }
        let map = parsed.sourceMap
        guard line > 0, line <= map.lineCount else { return }
        navigation.cancelDetachedJump()
        editor.rememberPreviewPosition(
            line: line, utf16Offset: map.utf16Range(ofLines: line ... line).location, sourceLength: map.utf16Length
        )
    }

    @ViewBuilder
    var previewPane: some View {
        switch PreviewRouter.previewKind(for: document.format) {
        case .markdown:
            VStack(spacing: 0) {
                let parsedFrame = parseSession.document.flatMap {
                    PreviewResourceParsedFrame(parserIdentity: parseSession.identity, document: $0)
                }
                // The renderer may still display cached older blocks while a new parse publishes.
                let frame = previewDisplayCache.output == nil || previewDisplayCache.frame == parsedFrame
                    ? parsedFrame : nil
                SecuredMarkdownResourceHost(
                    tabID: tab.id, document: document, sourceGeneration: document.mutationGeneration,
                    parsedFrame: frame, publishedText: parseSession.publishedText
                ) { loader, loadID in
                    markdownPreview(loader: loader, loadID: loadID)
                }
                .frame(minHeight: 30)
                PreviewResourcesNotice(model: model, document: document)
            }
            .onAppear {
                markdownPreviewNavigation?.mounted = (tab.id, scrollController)
                alignRestoredPreview()
            }
            .onChange(of: previewDisplayCache.frameID) { _, _ in
                alignRestoredPreview()
            }
            .onChange(of: scrollController.acceptedHeadingID) { _, _ in
                if let line = scrollController.lastVisibleSourceLine,
                   let editor = editorStore.existingSystem(for: identity) {
                    rememberPreviewLine(line, in: editor)
                }
            }
            .onDisappear {
                if let navigation = markdownPreviewNavigation, navigation.mounted?.scroll === scrollController {
                    navigation.mounted = nil
                }
            }
        case .html:
            HTMLPreviewPane(model: model, tab: tab, document: document, text: text)
        case .jsonOutline:
            // The JSON preview mode IS the outline: the same format-neutral
            // tree the sidebar shows, with collapse/selection/jump state
            // shared through `outlineController`. The leaf-level identifiers
            // (`jsonOutlinePreviewPane`, `jsonInvalidState`) live inside
            // `JSONOutlinePreviewView`.
            JSONOutlinePreviewView(outlineController: outlineController)
                .overlay(alignment: .topTrailing) { PreviewBusyIndicator(isVisible: jsonSession.isAnalyzing) }
        case .none:
            NoPreviewView(formatName: document.format.displayName(locale: locale))
        }
    }

    private func markdownPreview(loader: PreviewResourceImageLoader, loadID: UUID?) -> some View {
        let headingDisplay = currentHeadingDisplay
        return TextualMarkdownPreview(
            document: parseSession.document,
            text: parseSession.publishedText,
            theme: PreviewTheme(theme: themeController.current),
            linkResolver: PreviewLinkResolver(
                baseURL: document.fileURL,
                headingIndex: headingDisplay?.preparation.index
            ),
            controller: scrollController,
            resourceImageLoader: loader, resourceLoadID: loadID,
            blocks: previewDisplayCache.output, blocksFrameID: previewDisplayCache.frameID,
            mermaidFenceView: mermaidFenceView,
            d2FenceView: d2FenceView,
            graphvizFenceView: graphvizFenceView,
            mathContent: currentMathDisplay?.content ?? .pending,
            onMathSourceAction: { frameID, sourceID in
                showMathSource(frameID: frameID, sourceID: sourceID, diagnostic: false)
            },
            onHeadingAction: { heading, identity in
                guard let bindingID = headingDisplay?.bindingID else { return }
                showHeading(.init(bindingID: bindingID, heading: heading, identity: identity))
            }
        )
        .environment(\.previewOpenDocument) { [weak coordinator] url in
            coordinator?.openPreviewDocument(url)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 4) {
                PreviewContributionDiagnosticsBadge(
                    diagnostics: previewContributionSession.displayedDiagnostics(
                        currentRevision: parseSession.document?.revision,
                        documentIdentity: parseSession.identity, localeIdentifier: locale.identifier
                    )
                )
                MathPreviewNoticesView(display: currentMathDisplay) { frameID, sourceID in
                    showMathSource(frameID: frameID, sourceID: sourceID, diagnostic: true)
                }
                PreviewBusyIndicator(
                    isVisible: parseSession.isParsing || mathSession.isBusy || headingSession.phase == .analyzing
                )
            }
        }
    }
}

// MARK: - No preview

private struct NoPreviewView: View {
    let formatName: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "eye.slash")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
            Text("No preview for \(formatName)")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("noPreviewPane")
    }
}
