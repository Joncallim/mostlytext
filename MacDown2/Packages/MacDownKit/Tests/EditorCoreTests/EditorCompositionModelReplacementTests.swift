import AppKit
import Combine
@testable import EditorCore
import Foundation
import SwiftUI
import Testing

final class CompositionReplacementModel: ObservableObject {
    @Published var text: String

    init(_ text: String) {
        self.text = text
    }
}

private struct CompositionReplacementHost: View {
    @ObservedObject var model: CompositionReplacementModel
    let store: EditorTextSystemStore
    let identity: String
    let configuration: EditorConfiguration
    @State private var selection = NSRange(location: 0, length: 0)

    var body: some View {
        VStack {
            EditorView(
                text: Binding(get: { model.text }, set: { model.text = $0 }),
                identity: identity,
                configuration: configuration,
                store: store,
                onSelectionChange: { selection = $0 }
            )
            Text("sel \(selection.location)")
        }
    }
}

/// Mount through EditorView so the same observer as in the app publishes
/// undo and redo even when AppKit omits the ordinary edit notification.
@MainActor
func mountCompositionEditor(
    _ model: CompositionReplacementModel, configuration: EditorConfiguration = .default
) -> (EditorTextSystem, NSWindow) {
    let store = EditorTextSystemStore()
    let identity = UUID().uuidString
    let hosting = NSHostingView(rootView: CompositionReplacementHost(
        model: model, store: store, identity: identity, configuration: configuration
    ))
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled],
        backing: .buffered, defer: false
    )
    window.animationBehavior = .none
    window.contentView = hosting
    window.makeKeyAndOrderFront(nil)
    hosting.layoutSubtreeIfNeeded()
    let system = store.system(for: identity, initialText: model.text, configuration: configuration)
    return (system, window)
}

/// Final-head review (bcaea668) P1: while marked text is open `updateNSView` skips the model push, and the commit then
/// published the view's STALE text over a model replacement (external reload, Use Disk Version, Replace in Folder),
/// after which the next Save overwrote the external content with no conflict prompt.
@MainActor
struct EditorCompositionModelReplacementTests {
    /// Opens a composition ("ni"), optionally replaces the model text meanwhile, commits "你好", and returns the model.
    private func commitComposition(replacingModelWith replacement: String?) -> String {
        let model = CompositionReplacementModel("hello world")
        let (system, window) = mountCompositionEditor(model)
        defer { window.orderOut(nil) }
        window.makeFirstResponder(system.textView)
        system.selectedRange = NSRange(location: 5, length: 0)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        let unset = NSRange(location: NSNotFound, length: 0)
        system.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: unset)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        if let replacement {
            model.text = replacement
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        let before = system.composition.settlement
        var completions = 0
        system.compositionEndedObserver = { completions += 1 }
        system.textView.insertText("你好", replacementRange: unset)
        let expected = replacement == nil ? 1 : 0
        #expect(completions == expected)
        #expect(system.composition.settlement == before + UInt(expected))
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        if let replacement {
            #expect(system.text == replacement)
            #expect(!system.undoManager.canUndo)
            #expect(!system.undoManager.canRedo)
            system.selectedRange = NSRange(location: replacement.utf16.count, length: 0)
            system.textView.insertText("!", replacementRange: unset)
            #expect(system.text == replacement + "!")
            system.undoManager.undo()
            #expect(system.text == replacement)
            #expect(!system.undoManager.canUndo)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        return model.text
    }

    @Test func aModelReplacementDuringACompositionIsNotRevertedByTheCommit() {
        let result = commitComposition(replacingModelWith: "EXTERNAL VERSION FROM DISK")

        #expect(result == "EXTERNAL VERSION FROM DISK", "model after commit: \(result)")
        #expect(commitComposition(replacingModelWith: "z") == "z")
    }

    /// Control: without a model replacement the commit is published as before.
    @Test func anUndisturbedCompositionStillPublishesItsCommit() {
        let result = commitComposition(replacingModelWith: nil)

        #expect(result == "hello你好 world", "model after commit: \(result)")
    }

    @Test(arguments: ["日", "に", "日本", "🕊️\r\n語"])
    func convertingMarkedTextSettlesOnceAndPublishesOneEdit(_ converted: String) throws {
        let source = "👩🏻‍💻\r\n"
        let model = CompositionReplacementModel(source)
        let (system, window) = mountCompositionEditor(model)
        defer { window.orderOut(nil) }
        let view = system.textView
        try #require(window.makeFirstResponder(view))
        let unset = NSRange(location: NSNotFound, length: 0)
        system.selectedRange = NSRange(location: source.utf16.count, length: 0)
        let before = system.composition.settlement
        var writes: [String] = []
        var changes = 0
        var settled: [String] = []
        let observer = model.$text.dropFirst().sink { writes.append($0) }
        let notification = NotificationCenter.default.publisher(for: NSText.didChangeNotification, object: view)
            .sink { _ in changes += 1 }
        defer { observer.cancel(); notification.cancel() }
        system.compositionEndedObserver = { [weak view] in
            if let view {
                #expect(!view.hasMarkedText())
                settled.append(view.string)
            }
        }
        view.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: unset)
        try #require(view.hasMarkedText())
        #expect(settled.isEmpty)
        view.insertText(converted, replacementRange: unset)
        view.unmarkText()
        let expected = source + converted
        #expect(!view.hasMarkedText())
        #expect(system.text.utf8.elementsEqual(expected.utf8))
        #expect(system.lineIndex == EditorLineIndex(text: expected as NSString))
        #expect(system.selectedRange == NSRange(location: expected.utf16.count, length: 0))
        #expect(model.text.utf8.elementsEqual(expected.utf8))
        #expect(writes == [expected])
        #expect(changes == 1)
        #expect(settled == [expected])
        #expect(system.composition.settlement == before + 1)
    }
}
