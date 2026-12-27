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
        newDocumentGeneration &+= 1
        let keyWindow = overrideKeyWindow ?? NSApp.keyWindow

        let model = makeWindowModel()
        let controller = makeWindowController(model: model)
        (controller.window as? DocumentWindow)?.newDocumentGeneration = newDocumentGeneration
        let key = ObjectIdentifier(controller)
        model.onManagedDocumentLifetimePrepared = onNewDocumentLifetimePrepared
        let encoding = Self.defaultEncoding(from: appSettings.formats)
        // Start the recovery request in this same main-actor turn. A
        // regular enqueued Task lets AppKit present an idle placeholder
        // and dispatch typing before creation has even started.
        let task = Task.immediate { @MainActor [weak self, weak controller] in
            defer { self?.pendingNewDocumentTasks[key] = nil }
            guard let self, let controller else { return }
            let created = await model.newManagedDocument(encoding: encoding, presentWindow: {
                self.addController(controller, addingAsTab: addAsTab, keyWindow: keyWindow)
                if let window = controller.window as? DocumentWindow, window.isKeyWindow {
                    window.newDocumentFocus = NewDocumentFocus()
                }
            }, shouldPublish: {
                !Task.isCancelled && !controller.isClosed && self.controllers.contains { $0 === controller }
            })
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
        // An already prepared lifetime can finish in this turn.
        if model.isCreatingDocument, !controller.isClosed {
            pendingNewDocumentTasks[key] = task
        }
    }
}

extension DocumentWindow {
    /// SwiftUI can change responders itself while replacing the empty view.
    /// Wait for admission and attachment. Explicit navigation, existing
    /// input and loss of the key window take precedence.
    func finishNewDocumentFocus(editor: EditorTextSystem?) {
        guard let focus = newDocumentFocus, !focus.scheduled, let document = focus.document,
              let editor, document.identity.tabID.uuidString == editor.identity,
              editor.textView.window === self else { return }
        focus.scheduled = true
        Task { @MainActor [weak self, weak editor] in
            guard let self, let editor else { return }
            claimNewDocumentFocus(focus, editor: editor)
        }
    }

    /// Never buffer or replay a key. An unclaimed printable key while
    /// Creating Document is visible must not search the sidebar or
    /// prevent the next keystroke from reaching the new editor.
    func routeNewDocumentKey(_ event: NSEvent) -> Bool {
        guard let focus = newDocumentFocus else { return true }
        guard event.modifierFlags.isDisjoint(with: [.control, .command, .function]),
              let characters = event.charactersIgnoringModifiers, !characters.isEmpty,
              characters.rangeOfCharacter(from: .controlCharacters) == nil,
              !(firstResponder is NSText), attachedSheet == nil,
              (firstResponder as? NSTextInputClient)?.hasMarkedText() != true else {
            newDocumentFocus = nil
            return true
        }
        // Admission can beat the first SwiftUI layout. Finish the pending
        // layout in this window before dispatching the original event.
        if focus.document != nil, !focus.scheduled {
            contentView?.layoutSubtreeIfNeeded()
        }
        guard let owner = windowController as? WindowController,
              let identity = focus.document?.identity.tabID.uuidString,
              let editor = owner.editorStore.existingSystem(for: identity),
              editor.textView.window === self else {
            NSSound.beep()
            return false
        }
        claimNewDocumentFocus(focus, editor: editor)
        return firstResponder === editor.textView
    }

    private func claimNewDocumentFocus(_ focus: NewDocumentFocus, editor: EditorTextSystem) {
        guard newDocumentFocus === focus else { return }
        newDocumentFocus = nil
        guard let owner = windowController as? WindowController,
              let document = focus.document, document.isCurrent(in: owner),
              let tab = owner.model.tabStore.activeTab,
              (tab.previewLayout ?? DocumentEditorSplitView.defaultPreviewLayout(
                  from: owner.coordinator?.appSettings.previewExport
              )).showsEditor,
              editor.textView.window === self, owner.editorStore.existingSystem(for: editor.identity) === editor,
              isKeyWindow, attachedSheet == nil, !(firstResponder is NSText),
              (firstResponder as? NSTextInputClient)?.hasMarkedText() != true,
              owner.fileTreeModel.renamingURL == nil, owner.outlineListFocus.pending == nil,
              editor.canApplyCommandEdit, !editor.textView.isHiddenOrHasHiddenAncestor else { return }
        makeFirstResponder(editor.textView)
    }
}
