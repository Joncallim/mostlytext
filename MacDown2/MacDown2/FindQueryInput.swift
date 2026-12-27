import AppKit
import EditorCore
import SwiftUI

/// The window can give the field editor the very next keystroke, even when
/// SwiftUI has not yet processed a change in focus. Query state remains in
/// the per-tab model. Never look up a field by label, order or current text.
struct FindQueryInput: NSViewRepresentable {
    let model: EditorFindModel
    let label: String
    let navigate: (_ backwards: Bool) -> Void
    let close: () -> Void
    let focusChanged: () -> Void

    final class QueryField: NSTextField {
        weak var owner: EditorFindModel?
    }

    func makeCoordinator() -> Delegate {
        Delegate(input: self)
    }

    func makeNSView(context: Context) -> QueryField {
        let field = QueryField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityIdentifier("findBarQueryField")
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: QueryField, context: Context) {
        context.coordinator.input = self
        field.owner = model
        field.placeholderString = label
        field.setAccessibilityLabel(label)
        let query = model.query
        guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true,
              !field.stringValue.utf8.elementsEqual(query.utf8) else { return }
        field.stringValue = query
    }

    static func isComposing(in window: NSWindow?) -> Bool {
        (window?.firstResponder as? NSTextInputClient)?.hasMarkedText() == true
    }

    /// A menu key equivalent can bypass DocumentWindow.sendEvent.
    /// A field can also gain focus without any text editing notification.
    /// Refresh command eligibility only after the responder has changed.
    @discardableResult
    static func moveFocus(to target: NSResponder?, in window: NSWindow) -> Bool {
        let previous = window.firstResponder
        let accepted = window.makeFirstResponder(target)
        if previous !== window.firstResponder {
            (window as? DocumentWindow)?.coordinator?.commandStateDidChange()
        }
        return accepted
    }

    static func takeFocus(for model: EditorFindModel, in window: NSWindow) -> Bool {
        guard model.isActive, window.isKeyWindow, window.attachedSheet == nil, !isComposing(in: window),
              let root = window.contentView, let field = query(in: root, for: model),
              field.window === window, !field.isHiddenOrHasHiddenAncestor,
              moveFocus(to: field, in: window) else { return false }
        return field.currentEditor() === window.firstResponder
    }

    /// Restore keyboard ownership before SwiftUI removes the field editor.
    /// An active Find model alone is insufficient. The user may have moved
    /// to a different field since opening the dock.
    static func returnFocus(for model: EditorFindModel, to system: EditorTextSystem) {
        let source = system.textView
        guard model.isActive, let window = source.window, window.isKeyWindow, window.attachedSheet == nil,
              system.canApplyCommandEdit, source.isEditable, !source.isHiddenOrHasHiddenAncestor,
              !isComposing(in: window), let root = window.contentView,
              let field = query(in: root, for: model), !field.isHiddenOrHasHiddenAncestor,
              let receiver = window.firstResponder as? NSView,
              receiver === field.currentEditor() || field.enclosingScrollView
              .map({ receiver.isDescendant(of: $0) }) == true
        else { return }
        moveFocus(to: source, in: window)
    }

    private static func query(in root: NSView, for model: EditorFindModel) -> QueryField? {
        if let field = root as? QueryField, field.owner === model {
            return field
        }
        for view in root.subviews {
            if let field = query(in: view, for: model) {
                return field
            }
        }
        return nil
    }

    @MainActor
    final class Delegate: NSObject, NSTextFieldDelegate {
        var input: FindQueryInput

        init(input: FindQueryInput) {
            self.input = input
        }

        func controlTextDidBeginEditing(_: Notification) {
            input.focusChanged()
        }

        func controlTextDidEndEditing(_: Notification) {
            input.focusChanged()
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? QueryField, field.owner === input.model,
                  input.model.isActive, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
            else { return }
            input.model.query = field.stringValue
        }

        func control(_: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText(), input.model.isActive else { return false }
            switch command {
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                input.navigate(NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
            case #selector(NSResponder.cancelOperation(_:)):
                input.close()
            default:
                return false
            }
            return true
        }
    }
}
