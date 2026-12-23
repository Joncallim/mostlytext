import AppKit
import AppSettings
import Contributions
import EditorCore
import FileCore
import Highlighting
import JSONSupport
import MarkdownEngine
import OutlineUI
import Preview
import SwiftUI
import Themes
import UniformTypeIdentifiers
import WebKit
import Workspace

// MARK: - Source / preview split

struct DocumentEditorSplitView: View {
    let model: WorkspaceModel
    let document: FileCore.FileDocument
    let tab: WorkspaceTab
    let identity: String
    @Binding var text: String
    let editorStore: EditorTextSystemStore
    let findStore: EditorFindModelStore
    let highlightStore: SyntaxHighlightStore
    let parseStore: MarkdownParseStore
    let jsonAnalysisStore: JSONAnalysisStore
    let themeController: ThemeController
    @State var scrollController = ScrollSyncController()
    let outlineController: OutlineController

    @Environment(\.windowCoordinator) var coordinator
    @Environment(\.markdownPreviewNavigation) var markdownPreviewNavigation
    /// Not `private`: read by DocumentEditorSplitView+EditorPane.swift.
    @Environment(\.appSettings) var appSettings
    @Environment(\.locale) var locale

    /// Not `private`: read by DocumentEditorSplitView+Divider.swift, split
    /// out to stay under the type-body-length lint budget (matches
    /// DocumentEditorSplitView+AppSettings.swift's same reason).
    @GestureState var dividerTravel: CGFloat = 0
    /// Caret-only movement must refresh the status bar even when the text is
    /// unchanged. No notification is delivered for a pre-existing selection.
    @State var reportedSelection: NSRange?
    @State private var previewBlocks: [PreviewBlock]?
    @State private var previewBlocksFrame: PreviewResourceParsedFrame?
    @State var previewContributionSession = PreviewContributionSession()
    @State var previewDisplayCache = PreviewDisplayCache()
    @State var mathSession = MathPreviewSession()
    @State var headingSession = HeadingPreviewSession()
    @State var mathDisplay: MathPreviewDisplay?

    /// Not `private`: read by DocumentEditorSplitView+EditorPane.swift.
    var parseSession: MarkdownParseSession {
        parseStore.session(for: identity)
    }

    var jsonSession: JSONAnalysisSession {
        jsonAnalysisStore.session(for: identity)
    }

    /// Only Markdown formats may submit text to the Markdown parser.
    private var isMarkdown: Bool {
        PreviewRouter.previewKind(for: document.format) == .markdown
    }

    /// D7/E11: the JSON outline channel is gated on the exact JSON format id,
    /// mirroring the Markdown gate above.
    private var isJSON: Bool {
        document.format.id == "json"
    }

    private var previewLayout: PreviewLayoutMode {
        tab.previewLayout ?? Self.defaultPreviewLayout(from: appSettings?.previewExport)
    }

    /// Not `private`: read by DocumentEditorSplitView+EditorPane.swift.
    var editorConfiguration: EditorConfiguration {
        var config = EditorConfiguration.default
        if let editorSettings = appSettings?.editor {
            config.font = Self.resolvedFont(from: editorSettings.font)
            config.wrapsLines = editorSettings.wrapsLines
            config.showsInvisibles = editorSettings.showsInvisibles
        }
        config.scrollsPastEnd = false
        // EPIC-22 §6.11, Slice 4a: every format now gets a real, profile-
        // driven assist configuration — general mechanics (structural
        // pairing, Tab/Shift-Tab indent, Smart Home, Return-maintains-
        // indentation) for every format, Markdown's own additional behaviors
        // (list/blockquote continuation, symmetric delimiter pairing) only
        // for the exact Markdown format id. `WindowController` eagerly
        // creates a text system with `.default` (still `.disabled`) before
        // this format-specific configuration arrives, so a document can
        // never receive a transient assist configuration meant for a
        // different format.
        // The per-document Syntax Mode override (Slice 9d) governs editing
        // behaviour only; preview and outline gates keep using the file's
        // real `document.format`.
        let syntaxFormatID = tab.syntaxFormat.id
        let isMarkdown = syntaxFormatID == "markdown"
        config.editingAssists = Self.assistConfiguration(from: appSettings?.editor, isMarkdown: isMarkdown)
        config.languageProfile = LanguageEditingProfileRegistry.profile(for: syntaxFormatID)
        return config
    }

    var body: some View {
        splitContent
            .task(id: analysisOwner) {
                await loadInitialContent()
            }
            .onChange(of: SourceAnalysisText(text)) { _, source in
                mathSession.invalidate()
                headingSession.invalidate()
                mathDisplay = nil
                let newText = source.text
                // #35. Preview and Outline consume only their own format.
                // Skip Markdown and JSON analysis on unrelated edits.
                if isMarkdown {
                    parseSession.textDidChange(newText)
                }
                if isJSON {
                    jsonSession.textDidChange(newText)
                }
            }
            .task(id: previewAnalysisTrigger) {
                await refreshMathAnalysis()
            }
            .task(id: previewAnalysisTrigger) {
                await refreshHeadingAnalysis()
            }
            .task(id: mathPresentationTaskID) {
                await refreshMathPresentation()
            }
            .onDisappear {
                mathSession.invalidate()
                headingSession.invalidate()
                mathDisplay = nil
            }
            .onChange(of: tab.syntaxFormat.id) { _, _ in
                attachHighlighter()
            }
            .onChange(of: document.format.id) { _, _ in
                // The keyed task also starts the new parser when the text
                // itself did not change during Save As (#183 F05).
                resetInvalidPreviewMode()
            }
            .onChange(of: parseSession.document) { _, _ in
                refreshPreviewBlocks()
                refreshOutline()
            }
            .onChange(of: previewContributionSession.composition) { _, _ in
                refreshRenderedPreviewBlocks()
            }
            .onChange(of: locale.identifier) { _, _ in
                refreshOutline()
                refreshRenderedPreviewBlocks()
            }
            .task(id: contributionTaskID) {
                await refreshPreviewContributions()
                refreshRenderedPreviewBlocks()
            }
            .onChange(of: jsonSession.completedAnalysisCount) { _, _ in
                refreshJSONOutline()
            }
            .onChange(of: appSettings?.markdown) { _, newValue in
                // #35: `setOptions` reparses immediately (`textDidChange`
                // internally) — a Markdown-settings change must not trigger
                // a needless parse of a non-Markdown document's text.
                guard isMarkdown else { return }
                parseSession.setOptions(Self.markdownParseOptions(from: newValue))
            }
    }

    /// The editor/preview split. Split from `body` (and the observation
    /// modifiers kept in `body`) so the compiler can type-check each chain.
    private var splitContent: some View {
        GeometryReader { geometry in
            let proposed = DocumentSplit.dragged(previewLayout, in: geometry.size.width, by: dividerTravel)
            let displayed = DocumentSplit.displayed(proposed, in: geometry.size.width)
            VStack(spacing: 0) {
                findDock(visible: displayed.showsEditor, height: geometry.size.height)
                HStack(spacing: 0) {
                    if displayed.showsEditor {
                        editorPane
                            .frame(width: PreviewPaneWidths.editorWidth(in: geometry.size.width, layout: displayed))
                    }

                    if displayed.showsEditor, displayed.showsPreview {
                        divider(in: geometry, layout: previewLayout)
                    }

                    if displayed.showsPreview {
                        previewPane
                            // Keep the pane identifier from overwriting the
                            // identifiers on controls such as htmlPreviewModeToggle.
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("previewPane")
                            .frame(width: PreviewPaneWidths.previewWidth(
                                in: geometry.size.width,
                                layout: displayed
                            ))
                    }
                }
            }
        }
        .frame(minHeight: DocumentSplit.minimumHeight)
        .onChange(of: previewLayout.showsEditor) { _, _ in
            if previewLayout.showsPreview, PreviewRouter.previewKind(for: document.format) == .markdown {
                scrollController.previewWidthDidChange()
            }
        }
        .onChange(of: scrollController.targetSourceLine) { _, line in
            guard let line, let sourceMap = parseSession.document?.sourceMap else { return }
            let range = sourceMap.utf16Range(ofLines: line ... line)
            coordinator?.folderSearchNavigationDidChange()
            let editor = editorStore.existingSystem(for: identity)
            if previewLayout.showsEditor {
                editor?.scrollToVisible(utf16Range: range)
            } else if let editor {
                rememberPreviewLine(line, in: editor)
            }
            scrollController.targetSourceLine = nil
        }
        .onChange(of: outlineController.pendingJumpLineRange) { _, lineRange in
            guard lineRange != nil else { return }
            followMarkdownOutline()
        }
        .onChange(of: outlineController.pendingJSONJumpSourceRange) { _, sourceRange in
            guard sourceRange != nil else { return }
            let system = isJSON ? outlineTarget()?.editor : nil
            guard let range = outlineController.consumeJSONJump(forLiveText: system?.text), let system else { return }
            coordinator?.folderSearchNavigationDidChange()
            system.revealSelection(utf16Range: NSRange(range), flash: true, animated: true)
        }
    }

    /// Initial content load: parse the active format immediately (bypassing the
    /// debounce) and refresh both outline channels. Split out of `.task(id:)`
    /// so the compiler can type-check the view body.
    private func loadInitialContent() async {
        // #35: mirrors the exact-source change gate above — a non-Markdown,
        // non-JSON document (or a JSON document, for the Markdown side, and
        // vice versa) never reaches either parser, on open or on any later
        // edit.
        guard !Task.isCancelled, ownedDocument != nil else { return }
        if isMarkdown {
            let parser = parseSession
            parser.setOptions(Self.markdownParseOptions(from: appSettings?.markdown))
            await parser.parseNow(text)
            guard !Task.isCancelled, ownedDocument != nil,
                  parseStore.existingSession(for: identity) === parser else { return }
            refreshPreviewBlocks()
        }
        refreshOutline()
        if isJSON {
            let analyzer = jsonSession
            await analyzer.analyzeNow(text)
            guard !Task.isCancelled, ownedDocument != nil,
                  jsonAnalysisStore.existingSession(for: identity) === analyzer else { return }
        }
        refreshJSONOutline()
    }

    private func refreshPreviewBlocks() {
        guard let document = parseSession.document, let text = parseSession.publishedText else {
            previewBlocks = nil
            previewBlocksFrame = nil
            previewDisplayCache.reset()
            return
        }
        previewBlocksFrame = PreviewResourceParsedFrame(parserIdentity: parseSession.identity, document: document)
        previewBlocks = PreviewBlock.blocks(from: document, text: text)
        refreshRenderedPreviewBlocks()
    }

    private func refreshRenderedPreviewBlocks() {
        let liveFrame = parseSession.document.flatMap {
            PreviewResourceParsedFrame(parserIdentity: parseSession.identity, document: $0)
        }
        guard previewBlocksFrame == liveFrame else { return }
        let displayed = previewContributionSession.displayedBlocks(
            baseBlocks: previewBlocks, currentRevision: parseSession.document?.revision,
            documentIdentity: parseSession.identity, localeIdentifier: locale.identifier
        )
        previewDisplayCache.update(revision: parseSession.document?.revision, blocks: displayed, frame: liveFrame)
    }

    /// Keyed to document/tab identity, parsed revision, heading preparation,
    /// and selected language — never save state, dirty state, URL, or encoding.
    /// A non-text `FileDocument` mutation cannot invalidate a valid composed
    /// TOC (architecture takeover, pass 1/10).
    private var contributionTaskID: PreviewContributionTaskID {
        PreviewContributionTaskID(
            documentIdentity: parseSession.identity, parsedRevision: parseSession.document?.revision,
            headingBindingID: canPresentPreparedSource ? headingSession.publicationID : nil,
            localeIdentifier: locale.identifier
        )
    }

    private func refreshPreviewContributions() async {
        guard let document = parseSession.document, let text = parseSession.publishedText else { return }
        let frame = PreviewResourceParsedFrame(parserIdentity: parseSession.identity, document: document)
        let base = previewBlocksFrame == frame ? previewBlocks : nil
        await previewContributionSession.refresh(
            taskID: contributionTaskID, document: document, text: text,
            baseBlocks: base ?? PreviewBlock.blocks(from: document, text: text),
            headingState: headingContributionState, locale: locale
        )
    }

    /// Save As invalidation: a persisted preview mode the new format cannot
    /// display is dropped (back to the format default) and the session is
    /// re-saved so the stale mode is not restored after relaunch.
    private func resetInvalidPreviewMode() {
        guard let mode = tab.previewMode, !PreviewRouter.supports(mode, for: document.format) else { return }
        model.tabStore.setPreviewMode(nil, for: tab.id)
        coordinator?.scheduleSaveSession()
    }
}

private extension DocumentEditorSplitView {
    /// D2: no parse of its own — a pure readout of the same `parseSession`
    /// the preview already reads.
    func refreshOutline() {
        let name = document.format.displayName(locale: locale)
        if !isMarkdown, !isJSON {
            outlineController.showUnsupportedFormat(name, documentIdentity: parseSession.identity)
            return
        }
        outlineController.update(
            document: parseSession.document,
            isMarkdown: isMarkdown,
            formatName: name,
            documentIdentity: parseSession.identity
        )
    }

    /// E11: a pure readout of the JSON analysis session. The format gate
    /// lives in the controller (`formatID == "json"`), so a Save As away
    /// from JSON clears the channel.
    func refreshJSONOutline() {
        outlineController.updateJSON(
            result: jsonSession.result,
            formatID: document.format.id
        )
    }

    /// Save As can change format and document lifetime without changing the
    /// tab or a single byte. Cancel the original task and check again on return.
    struct AnalysisOwner: Equatable {
        let tab: String
        let lifetime: UUID
        let format: String
    }

    var analysisOwner: AnalysisOwner {
        AnalysisOwner(tab: identity, lifetime: document.recoveryEpoch, format: document.format.id)
    }

    var ownedDocument: FileCore.FileDocument? {
        guard model.tabStore.activeTabID?.uuidString == identity, let live = model.activeDocument,
              live.recoveryEpoch == document.recoveryEpoch, live.format.id == document.format.id
        else { return nil }
        return live
    }

    /// A late action in a previous tab must never target the new text view.
    func outlineTarget() -> (text: String, editor: EditorTextSystem?)? {
        guard let live = ownedDocument else { return nil }
        guard previewLayout.showsEditor else { return (live.text, nil) }
        guard let system = editorStore.existingSystem(for: identity),
              system.canApplyCommandEdit, live.text.isExactlyEqual(to: system.text)
        else { return nil }
        return (live.text, system)
    }

    func followMarkdownOutline() {
        let target = isMarkdown ? outlineTarget() : nil
        guard let lines = outlineController.consumeMarkdownJump(in: parseSession, forLiveText: target?.text),
              let map = parseSession.document?.sourceMap else { return }
        // Both panes use the same admitted source. Hold late editor frames
        // until the reveal has settled so they cannot drive Preview back.
        scrollController.jump(toLine: lines.lowerBound)
        coordinator?.folderSearchNavigationDidChange()
        if let editor = target?.editor {
            let hold = scrollController.holdJumpUntilEditorSettles()
            let scroll = scrollController
            let range = map.utf16Range(ofLines: lines)
            editor.revealSelection(utf16Range: range, flash: true, animated: true) { [weak scroll] in
                scroll?.releaseJumpHold(hold)
            }
        } else if !previewLayout.showsEditor, let target {
            rememberOutlineSelection(map.utf16Range(ofLines: lines), matching: target.text)
        }
    }
}
