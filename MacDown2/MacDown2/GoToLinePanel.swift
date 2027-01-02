import AppKit
import EditorCore
import FileCore
import Preview
import SwiftUI

/// The Ctrl-G "Go to Line/Column" panel (epic-22-implementation.md §6.7,
/// §17 Slice 2b).
///
/// Ownership mirrors `CommandPalettePanel` exactly (see its own doc comment
/// for the full rationale): `NSPanel.isReleasedWhenClosed` defaults to
/// `false`, so `WindowCoordinator` holds this panel strongly for exactly as
/// long as it is open (`goToLinePanel` in `WindowCoordinator+GoToLine.swift`),
/// releasing it via `windowWillClose` → `goToLinePanelDidClose`. Unlike the
/// command palette (app-wide, can act on any window), this panel only ever
/// targets the one document it was opened from, so it resolves its target
/// `EditorTextSystem` once, from `originController`, the same way
/// `TextFilterCoordinator.editingTarget(for:)` resolves a text filter's
/// target — not via `NSApp.keyWindow` at submit time, which would silently
/// jump in the wrong window if focus moved while the panel was open.
@MainActor
final class GoToLinePanel: NSPanel, NSWindowDelegate {
    private weak var coordinator: WindowCoordinator?
    private(set) weak var originController: WindowController?
    private var document: DocumentActionAuthority?
    private let fieldSubmission = FieldSubmission()

    override func sendEvent(_ event: NSEvent) {
        fieldSubmission.dispatch(event, in: self) { super.sendEvent(event) }
    }

    convenience init(coordinator: WindowCoordinator, originController: WindowController?) {
        self.init(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 100),
            styleMask: [.titled, .fullSizeContentView, .closable],
            backing: .buffered,
            defer: false
        )
        self.coordinator = coordinator
        self.originController = originController
        document = originController.flatMap { DocumentActionAuthority(model: $0.model) }
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        level = .floating
        delegate = self

        let view = GoToLineView(
            onSubmit: { [weak self] input in
                guard let self, self.coordinator?.goToLinePanel === self,
                      !fieldSubmission.isConfirmingInput else { return }
                jump(to: input)
                close()
            },
            onCancel: { [weak self] in self?.close() }
        )
        contentView = NSHostingView(rootView: view)
    }

    /// Parses `input`, resolves the origin's active `EditorTextSystem`, and
    /// jumps. Invalid or out-of-range input never crashes or no-ops
    /// silently on a parse failure — an unparsable line defaults to line 1,
    /// and `EditorLineIndex.utf16Offset(forLine:column:in:)`'s own clamping
    /// handles genuinely out-of-range numbers, matching this type's
    /// clamping convention throughout (§6.7). The panel filters out
    /// submissions that belong to the input method before calling here.
    func jump(to input: String) {
        guard let originController, let document, document.isCurrent(in: originController),
              let activeTab = originController.model.tabStore.activeTab,
              let textSystem = originController.editorStore.existingSystem(for: activeTab.id.uuidString),
              !textSystem.textView.hasMarkedText()
        else { return }

        let (line, column) = Self.parse(input)
        // `textSystem.text` materializes the whole document, which this
        // codebase avoids on every-keystroke paths (`EditorTextSystem+LineIndex.swift`)
        // — but Go to Line is a rare, one-shot user action, not a hot path,
        // so the §11 no-copy discipline does not apply here.
        let text = textSystem.text
        let offset = textSystem.lineIndex.utf16Offset(forLine: line, column: column ?? 1, in: text as NSString)
        let layout = activeTab.previewLayout ?? DocumentEditorSplitView.defaultPreviewLayout(
            from: coordinator?.appSettings.previewExport
        )
        if layout == .previewOnly, PreviewRouter.previewKind(for: activeTab.document.format) == .markdown {
            guard activeTab.document.text.isExactlyEqual(to: text),
                  textSystem.isDetachedFromEditorView, textSystem.textView.window == nil,
                  !textSystem.isPerformingEditingAssist, !textSystem.isPerformingProgrammaticTextUpdate
            else { return }
            coordinator?.folderSearchNavigationDidChange()
            jumpInPreview(at: offset, text: text, editor: textSystem, owner: originController, id: activeTab.id)
            return
        }
        coordinator?.folderSearchNavigationDidChange()
        var previewJump: (scroll: ScrollSyncController, line: Int)?
        if let preview = originController.markdownPreviewNavigation.mounted, preview.tabID == activeTab.id,
           !preview.scroll.map.entries.isEmpty,
           let parse = originController.parseStore.existingSession(for: activeTab.id.uuidString),
           parse.publishedText?.isExactlyEqual(to: text) == true, let sourceMap = parse.document?.sourceMap {
            previewJump = (preview.scroll, sourceMap.line(atUTF16Offset: offset))
        }
        // The editor's animation frames can arrive late on a busy machine, so
        // keep them from driving Preview until the animation has ended.
        let hold = previewJump?.scroll.holdJumpUntilEditorSettles()
        let scroll = previewJump?.scroll
        textSystem.revealSelection(
            utf16Range: NSRange(location: offset, length: 0), flash: true, animated: true
        ) { [weak scroll] in
            guard let hold else { return }
            scroll?.releaseJumpHold(hold)
        }
        // TextKit reports provisional viewport positions during an animated jump.
        // After synchronous editor layout, give Preview the same source destination and suppress scroll echoes.
        if let previewJump {
            previewJump.scroll.jump(toLine: previewJump.line)
        }
        focusDestination(textSystem, at: offset, in: originController)
    }

    /// In Preview Only the retained editor has no usable layout. Select
    /// first, since a change of selection cancels any older reading request.
    /// A later Preview gesture can replace the line without moving the caret.
    private func jumpInPreview(
        at offset: Int, text: String, editor: EditorTextSystem, owner: WindowController, id: UUID
    ) {
        let index = editor.lineIndex
        let line = index.line(atUTF16Offset: offset)
        let revision = editor.contentRevision
        let caret = NSRange(location: offset, length: 0)
        editor.selectionSet = EditorSelectionSet(single: caret)
        guard document?.isCurrent(in: owner) == true, editor.contentRevision == revision,
              editor.isDetachedFromEditorView, !editor.textView.hasMarkedText(),
              editor.selectedRange == caret else { return }
        let start = index.lineStartOffsets[line - 1]
        editor.rememberPreviewPosition(line: line, utf16Offset: start, sourceLength: index.utf16Length)

        // The source command is valid before Preview finishes preparing.
        // Never use an older displayed block map to navigate a newer parse.
        let navigation = owner.markdownPreviewNavigation
        navigation.cancelDetachedJump()
        guard let preview = navigation.mounted, preview.tabID == id, !preview.scroll.map.entries.isEmpty,
              let parse = owner.parseStore.existingSession(for: id.uuidString),
              let parsed = parse.document, let frame = navigation.displayedFrame,
              frame == PreviewResourceParsedFrame(parserIdentity: parse.identity, document: parsed),
              parse.publishedText?.isExactlyEqual(to: text) == true
        else { return }
        navigation.jumpWhileDetached(
            to: parsed.sourceMap.line(atUTF16Offset: offset), start: start, editor: editor, model: owner.model
        )
    }

    /// The panel is still key here. Set the document's responder before
    /// closing so the next key reaches the destination even from Outline
    /// or the status bar. A late animation must never take focus back.
    private func focusDestination(_ editor: EditorTextSystem, at offset: Int, in owner: WindowController) {
        let view = editor.textView
        guard let coordinator, coordinator.goToLinePanel === self, isKeyWindow, NSApp.isActive,
              document?.isCurrent(in: owner) == true, let window = owner.window,
              window.isMainWindow, window.isVisible, window.attachedSheet == nil,
              let tab = owner.model.tabStore.activeTab,
              (tab.previewLayout ?? DocumentEditorSplitView.defaultPreviewLayout(
                  from: coordinator.appSettings.previewExport
              )).showsEditor,
              owner.editorStore.existingSystem(for: tab.id.uuidString) === editor,
              owner.fileTreeModel.renamingURL == nil, owner.outlineListFocus.pending == nil,
              view.window === window, view.isEditable, !view.isHiddenOrHasHiddenAncestor,
              editor.canApplyCommandEdit, !FindQueryInput.isComposing(in: window),
              editor.selectedRange == NSRange(location: offset, length: 0), window.firstResponder !== view
        else { return }
        FindQueryInput.moveFocus(to: view, in: window)
    }

    /// Parses `"line[:column]"`. A missing or non-numeric line defaults to
    /// line 1 rather than rejecting the input outright — Go to Line is a
    /// quick, low-stakes action, and this codebase's own `EditorLineIndex`
    /// convention throughout is to clamp rather than error on out-of-range
    /// input. `omittingEmptySubsequences: false` matters for a leading colon
    /// (`":3"`): omitting empty subsequences (the default) would drop the
    /// empty line component entirely, shifting "3" into the line position
    /// and silently jumping to line 3 instead of column 3 on the current
    /// line 1 (hostile review finding, PR #126).
    static func parse(_ input: String) -> (line: Int, column: Int?) {
        let parts = input.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let line = parts.first.flatMap(number) ?? 1
        let column = parts.count > 1 ? number(parts[1]) : nil
        return (line, column)
    }

    /// An integer from user text: surrounding spaces are ignored, and a number too large for
    /// `Int` saturates (so "99999999999999999999" goes to the last line, as any other
    /// out-of-range number does) instead of failing and silently jumping to line 1.
    private static func number(_ text: Substring) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let value = Int(trimmed) {
            return value
        }
        let digits = trimmed.drop { $0 == "+" || $0 == "-" }
        guard !digits.isEmpty, trimmed.count - digits.count <= 1, digits.allSatisfy(\.isASCII),
              digits.allSatisfy(\.isNumber)
        else { return nil }
        return trimmed.hasPrefix("-") ? Int.min : Int.max
    }

    func windowWillClose(_: Notification) {
        coordinator?.goToLinePanelDidClose(self)
    }
}
