import EditorCore
import ExportService
import FileCore
import Foundation
import MarkdownEngine
import Preview

extension DocumentEditorSplitView {
    /// An explicit Outline click selects its source even in Preview Only.
    /// Retain the selection for a later remount without revealing a hidden
    /// view, moving focus or authorizing any edits on a detached system.
    func rememberOutlineSelection(_ range: NSRange, matching source: String, markdownLine: Int? = nil) {
        guard let editor = editorStore.existingSystem(for: identity),
              editor.isDetachedFromEditorView, editor.textView.window == nil,
              !editor.textView.hasMarkedText(), !editor.isPerformingEditingAssist,
              !editor.isPerformingProgrammaticTextUpdate,
              source.isExactlyEqual(to: editor.text) else { return }
        editor.selectionSet = EditorSelectionSet(single: range)
        // Changing the selection cancels any earlier reading request.
        // Bind the new one to that selection and the current Preview.
        if let markdownLine {
            rememberPreviewLine(markdownLine, in: editor)
        }
    }

    struct PreviewAnalysisTrigger: Equatable {
        let source: PreviewSourceStamp
        let settlement: UInt
    }

    /// A parse can finish while marked text prevents binding its source.
    /// Ending the composition may leave the parse revision unchanged.
    var previewAnalysisTrigger: PreviewAnalysisTrigger? {
        guard let live = coordinator?.previewLiveSource(in: model, identity: identity),
              let editor = editorStore.existingSystem(for: identity) else { return nil }
        return .init(source: live.stamp, settlement: editor.composition.settlement)
    }

    /// A language change may request a new presentation while the editor
    /// temporarily disagrees with the prepared source. Do not identify
    /// that fallback by the ID of the preparation it could not consume.
    var canPresentPreparedSource: Bool {
        guard let editor = editorStore.existingSystem(for: identity) else { return false }
        _ = editor.composition.settlement
        return !editor.textView.hasMarkedText()
    }

    var currentHeadingDisplay: HeadingPreviewSession.Display? {
        guard let binding = headingSession.binding,
              previewContributionSession.headingBindingID == binding.id,
              previewDisplayCache.revision == parseSession.document?.revision,
              let composed = previewContributionSession.composition.blocks,
              previewDisplayCache.input == composed,
              !previewContributionSession.composition.diagnostics.contains(where: {
                  $0.contributionID == "toc" && $0.severity == .error
              }),
              let preparation = headingSession.currentPreparation(
                  live: coordinator?.previewLiveSource(in: model, identity: identity)
              ) else { return nil }
        return .init(bindingID: binding.id, preparation: preparation)
    }

    var headingContributionState: PreviewContributionAdapter.HeadingState {
        guard canPresentPreparedSource else { return .preparing }
        let live = coordinator?.previewLiveSource(in: model, identity: identity)
        if let preparation = headingSession.currentPreparation(live: live) {
            return .prepared(preparation)
        }
        if headingSession.phase == .failed, headingSession.binding?.isCurrent(live) == true {
            return .unavailable
        }
        return .preparing
    }

    func refreshHeadingAnalysis() async {
        guard let coordinator, let live = coordinator.previewLiveSource(in: model, identity: identity),
              let document = parseSession.document else {
            headingSession.invalidate()
            return
        }
        if headingSession.currentPreparation(live: live) != nil {
            return
        }
        let candidate = PreviewSourceBinding(stamp: live.stamp, source: live.publishedText)
        await headingSession.refresh(binding: candidate, document: document) { [weak coordinator, weak model] in
            guard let model else { return nil }
            return coordinator?.previewLiveSource(in: model, identity: identity)
        }
    }

    func showHeading(_ action: HeadingPreviewAction) {
        coordinator?.showHeading(
            in: model,
            identity: identity,
            session: headingSession,
            action: action,
            scroll: scrollController
        )
    }
}
