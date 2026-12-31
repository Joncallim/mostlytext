import AppKit
@testable import EditorCore
import Foundation
import SwiftUI
import Testing

/// Mounting helpers for `EditorViewRealMountTests`: hosts a real
/// `EditorView` in an `NSHostingView`/`NSWindow` so `makeNSView`,
/// `updateNSView` and `dismantleNSView` run through SwiftUI itself.
@MainActor
enum EditorViewRealMountSupport {
    @MainActor
    final class Document {
        var text: String

        init(_ text: String) {
            self.text = text
        }

        var binding: Binding<String> {
            Binding(get: { self.text }, set: { self.text = $0 })
        }
    }

    struct Mounted {
        let document: Document
        let hostingView: NSHostingView<EditorView>
        let window: NSWindow
        let store: EditorTextSystemStore
        let identity: String
    }

    static func goToEnd(_ end: NSRange, in system: EditorTextSystem, keyboard: Bool) throws {
        guard keyboard else {
            system.revealSelection(utf16Range: end, flash: false)
            return
        }
        try press(system.textView, key: 125, text: "\u{F701}", modifiers: [.command, .function, .numericPad])
        try #require(system.selectedRange == end)
    }

    static func press(
        _ view: NSTextView, key: UInt16, text: String, modifiers: NSEvent.ModifierFlags = []
    ) throws {
        let window = try #require(view.window)
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: key
        ))
        view.keyDown(with: event)
        window.displayIfNeeded()
    }

    static func mount(
        initialText: String,
        store: EditorTextSystemStore = EditorTextSystemStore(),
        identity: String = UUID().uuidString,
        contentRect: NSRect = NSRect(x: 0, y: 0, width: 400, height: 300),
        configuration: EditorConfiguration = .default,
        onLayoutChange: (() -> Void)? = nil
    ) -> Mounted {
        // An immutable getter would present the original text as an
        // external replacement before Undo, cancelling the action.
        let document = Document(initialText)

        let hostingView = NSHostingView(rootView: EditorView(
            text: document.binding,
            identity: identity,
            configuration: configuration,
            store: store,
            onLayoutChange: onLayoutChange
        ))
        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        // The test retains the window through teardown; keep AppKit from
        // releasing it again when close() removes it from the window list.
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none // headless tests: window transition animations leak blocked dispatch workers
        window.contentView = hostingView
        window.makeKeyAndOrderFront(nil)
        hostingView.layoutSubtreeIfNeeded()

        return Mounted(document: document, hostingView: hostingView, window: window, store: store, identity: identity)
    }

    static func waitForSignal(_ stream: AsyncStream<Void>, timeout: Duration = .seconds(2)) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                var iterator = stream.makeAsyncIterator()
                return await iterator.next() != nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
    }

    static func close(_ mounted: Mounted) {
        mounted.window.contentView = nil
        mounted.window.close()
    }

    static func pushModelText(
        _ newText: String, into mounted: Mounted,
        onSelectionChange: ((NSRange) -> Void)? = nil
    ) {
        mounted.document.text = newText
        mounted.hostingView.rootView = EditorView(
            text: mounted.document.binding,
            identity: mounted.identity,
            configuration: .default,
            store: mounted.store,
            onSelectionChange: onSelectionChange
        )
        mounted.hostingView.layoutSubtreeIfNeeded()
    }

    static func findScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }
        for subview in view.subviews {
            if let found = findScrollView(in: subview) {
                return found
            }
        }
        return nil
    }

    /// SwiftUI reaches teardown through the `NSViewRepresentable` requirement
    /// (`static func dismantleNSView`). Dispatching through the generic
    /// constraint is what proves the implementation is the protocol witness; an
    /// instance method of the same name is never called this way (#183 F09).
    static func dismantleThroughTheProtocol<V: NSViewRepresentable>(
        _: V.Type,
        _ view: V.NSViewType,
        _ coordinator: V.Coordinator
    ) {
        V.dismantleNSView(view, coordinator: coordinator)
    }
}

extension EditorViewRealMountTests {
    enum NextStep: CaseIterable {
        case none, replace, navigate, detach
    }

    @Test("Replacing text reports the live selection after the view finishes updating", arguments: NextStep.allCases)
    func selectionAfterReplacement(_ next: NextStep) async throws {
        let host = EditorViewRealMountSupport.self
        let mounted = host.mount(initialText: "A longer document")
        defer { host.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let scroll = try #require(system.scrollView)
        let coordinator = try #require(system.textView.delegate as? EditorView.Coordinator)
        system.selectedRange = NSRange(location: 5, length: 3)

        var reports: [NSRange] = []
        func replace(_ text: String) {
            host.pushModelText(text, into: mounted) { range in
                reports.append(range)
            }
            #expect(system.text == text)
            #expect(reports.isEmpty, "Do not update the status bar from inside a SwiftUI view update")
        }

        replace("猫🪴")
        let first = try #require(coordinator.sync.pendingSelection)
        switch next {
        case .none:
            break
        case .replace:
            replace("Another document")
        case .navigate:
            system.selectedRange = NSRange(location: 1, length: 2)
            #expect(reports == [system.selectedRange])
        case .detach:
            host.dismantleThroughTheProtocol(EditorView.self, scroll, coordinator)
        }

        let last = coordinator.sync.pendingSelection
        #expect(first.isCancelled == (next != .none))
        await first.value
        await last?.value
        #expect(coordinator.sync.pendingSelection == nil)
        let expected = next == .detach ? [] : [system.selectionSet.primaryRange]
        #expect(reports == expected)
        #expect(system.text == mounted.document.text)
    }
}
