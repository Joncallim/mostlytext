import AppKit
import EditorCore
import Workspace

/// The window is already on screen while recovery admission is pending.
/// A later mount may only complete the original keyboard handoff.
@MainActor
final class NewDocumentFocus {
    var document: DocumentActionAuthority?
    var scheduled = false
}

/// `newDocument()`. Split out of `WindowCoordinator.swift`'s main class body
/// to stay under the `file_length` lint budget, matching
/// `WindowCoordinator+SessionRestore.swift`'s same reason.
extension WindowCoordinator {
    /// Creates a new untitled document window. When `addAsTab` is `true` and a
    /// key window exists, the new window is added as a tab of the key window.
    /// - Parameter relativeTo: when non-`nil`, used as the tab host instead
    ///   of `NSApp.keyWindow` — the command palette passes its captured
    ///   origin window here so "New Tab" targets the window the palette was
    ///   opened from rather than the palette itself (post-review
    ///   finding #7).
    /// - Parameter initialText: when non-`nil`, seeds the new document's
    ///   text once its managed lifetime is ready — used by the first-run
    ///   welcome screen's "Open a Sample Document" action. `nil` keeps
    ///   today's plain empty-untitled-document behavior.
    func newDocument(
        addAsTab: Bool = false,
        relativeTo overrideKeyWindow: NSWindow? = nil,
        initialText: String? = nil
    ) {
        let keyWindow = overrideKeyWindow ?? NSApp.keyWindow

        let model = makeWindowModel()
        let controller = makeWindowController(model: model)
        addController(controller, addingAsTab: addAsTab, keyWindow: keyWindow)
        if let window = controller.window as? DocumentWindow, window.isKeyWindow {
            window.newDocumentFocus = NewDocumentFocus()
        }
        let key = ObjectIdentifier(controller)
        model.onManagedDocumentLifetimePrepared = { [weak self] in
            await self?.onNewDocumentLifetimePrepared?()
        }
        let encoding = Self.defaultEncoding(from: appSettings.formats)
        pendingNewDocumentTasks[key] = Task { @MainActor [weak self, weak controller] in
            defer { self?.pendingNewDocumentTasks[key] = nil }
            guard let self, let controller else { return }
            let created = await model.newManagedDocument(encoding: encoding) {
                !Task.isCancelled && !controller.isClosed && self.controllers.contains { $0 === controller }
            }
            guard created else {
                (controller.window as? DocumentWindow)?.newDocumentFocus = nil
                return
            }
            if let initialText {
                model.tabStore.updateActiveDocument { $0.updatingText(initialText) }
            }
            guard let window = controller.window as? DocumentWindow, let focus = window.newDocumentFocus,
                  let tab = model.tabStore.activeTab,
                  (tab.previewLayout ?? DocumentEditorSplitView.defaultPreviewLayout(
                      from: appSettings.previewExport
                  )) != .previewOnly else {
                (controller.window as? DocumentWindow)?.newDocumentFocus = nil
                return
            }
            focus.document = DocumentActionAuthority(model: model)
            window.finishNewDocumentFocus(editor: controller.editorStore.existingSystem(for: tab.id.uuidString))
        }
    }
}

extension DocumentWindow {
    /// SwiftUI can change responders itself while replacing the empty view.
    /// Wait for both admission and attachment. A click, key press or loss
    /// of the key window has priority, even before a text view exists.
    func finishNewDocumentFocus(editor: EditorTextSystem?) {
        guard let focus = newDocumentFocus, !focus.scheduled, let document = focus.document,
              let editor, document.identity.tabID.uuidString == editor.identity,
              editor.textView.window === self else { return }
        focus.scheduled = true
        Task { @MainActor [weak self, weak editor] in
            guard let self, newDocumentFocus === focus else { return }
            newDocumentFocus = nil
            guard let owner = windowController as? WindowController, document.isCurrent(in: owner),
                  let editor, editor.textView.window === self,
                  owner.editorStore.existingSystem(for: editor.identity) === editor,
                  isKeyWindow, attachedSheet == nil, !(firstResponder is NSText),
                  owner.fileTreeModel.renamingURL == nil, owner.outlineListFocus.pending == nil,
                  editor.canApplyCommandEdit, !editor.textView.isHiddenOrHasHiddenAncestor else { return }
            makeFirstResponder(editor.textView)
        }
    }
}
