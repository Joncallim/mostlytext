import AppKit
@testable import EditorCore
import Foundation
@testable import Highlighting
import SwiftUI
import Testing
import Themes

@MainActor
@Suite("Caret visibility during Markdown redraw", .serialized)
struct ViewportCaretReflowTests {
    enum Scenario: CaseIterable {
        case paragraph, wrapped, readerScroll, focusChange
    }

    @Test(arguments: Scenario.allCases)
    func finalColourCannotDisplaceTheVisibleInsertionPoint(_ scenario: Scenario) async throws {
        let marker = scenario == .wrapped ? "Final" : "\n\n## Final"
        let source = String(repeating: "plain words ", count: 25) + marker + "\n\n"
            + String(repeating: "ordinary paragraph\n", count: 53000)
        let model = ReflowSource(source)
        let store = EditorTextSystemStore()
        let syntax = SyntaxHighlightStore()
        let identity = UUID().uuidString
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: .default, store: store
        ))
        let frame = NSRect(x: 0, y: 0, width: 550, height: 290)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        host.frame = frame
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { syntax.evictAll(); window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let view = system.textView
        let highlighter = try #require(syntax.highlighter(
            for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
        ) as? NeonSyntaxHighlighter)
        try #require(window.makeFirstResponder(view))
        try await checkReflow(system, highlighter: highlighter, model: model, scenario: scenario)
    }

    private func checkReflow(_ system: EditorTextSystem, highlighter: NeonSyntaxHighlighter,
                             model: ReflowSource, scenario: Scenario) async throws {
        let source = model.text
        let view = system.textView
        let scroll = try #require(view.enclosingScrollView)
        let container = try #require(view.textContainer)
        let session = try #require(highlighter.viewportSession)
        let painter = try #require(highlighter.viewportPainter)
        await session.waitForPendingParse()
        let heading = (source as NSString).range(of: "Final")
        let insertion = NSRange(location: heading.location, length: 0)
        system.revealSelection(utf16Range: insertion, flash: false)
        container.widthTracksTextView = false
        let before = try #require(system.visibleUTF16Range)
        try #require(NSLocationInRange(insertion.location, before))
        scroll.contentView.postsBoundsChangedNotifications = false
        let publish = try #require(session.onPublication)
        let clip = scroll.contentView.bounds
        var displaced: NSRange?
        var wrappedCaret: CGRect?
        defer { session.onPublication = publish }
        session.onPublication = { reason in
            publish(reason)
            guard case .parsed = reason else { return }
            // Layout can substitute a new estimate without changing the clip.
            // Reflow a preceding paragraph during the same publication turn.
            container.size.width = 100
            displaced = system.visibleUTF16Range
            switch scenario {
            case .paragraph: break
            case .wrapped: wrappedCaret = system.insertionRect(view.selectedRange(), in: scroll)
            case .readerScroll: system.scrollOffset = clip.minY
            case .focusChange: view.window?.makeFirstResponder(nil)
            }
        }
        view.insertText("z", replacementRange: insertion)
        await session.waitForPendingParse()
        let shifted = try #require(displaced)
        if scenario == .wrapped {
            let moved = try #require(wrappedCaret)
            try #require(moved.minY > clip.maxY)
            try #require(NSLocationInRange(insertion.location, shifted))
        } else {
            try #require(NSMaxRange(shifted) <= insertion.location)
        }
        for _ in 0 ..< 100 where painter.hasPendingCoverageCheck {
            await Task.yield()
        }
        try #require(!painter.hasPendingCoverageCheck)
        try verifyPosition(system, insertion: insertion, scenario: scenario)
        #expect(view.selectedRange() == NSRange(location: insertion.location + 1, length: 0))
        #expect(model.text == (source as NSString).replacingCharacters(in: insertion, with: "z"))
        #expect(view.string == model.text)
    }

    private func verifyPosition(_ system: EditorTextSystem, insertion: NSRange, scenario: Scenario) throws {
        let view = system.textView
        let scroll = try #require(view.enclosingScrollView)
        let final = try #require(system.visibleUTF16Range)
        if scenario == .wrapped {
            let caret = try #require(system.insertionRect(view.selectedRange(), in: scroll))
            #expect(caret.minY >= scroll.contentView.bounds.minY)
            #expect(caret.maxY <= scroll.contentView.bounds.maxY)
        } else {
            #expect(NSLocationInRange(insertion.location + 1, final) == (scenario == .paragraph))
        }
    }
}

@MainActor
private final class ReflowSource {
    var text: String
    init(_ text: String) {
        self.text = text
    }
}
