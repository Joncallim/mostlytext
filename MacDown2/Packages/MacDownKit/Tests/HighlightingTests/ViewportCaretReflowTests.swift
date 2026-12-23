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
    @Test(arguments: [false, true])
    func finalColourCannotDisplaceTheVisibleInsertionPoint(readerScrolled: Bool) async throws {
        let source = String(repeating: "plain words ", count: 25) + "\n\n## Final\n\n"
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
        try await checkReflow(system, highlighter: highlighter, model: model, readerScrolled: readerScrolled)
    }

    private func checkReflow(_ system: EditorTextSystem, highlighter: NeonSyntaxHighlighter,
                             model: ReflowSource, readerScrolled: Bool) async throws {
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
        defer { session.onPublication = publish }
        session.onPublication = { reason in
            publish(reason)
            guard case .parsed = reason else { return }
            // Layout can substitute a new estimate without changing the clip.
            // Reflow a preceding paragraph during the same publication turn.
            container.size.width = 100
            displaced = system.visibleUTF16Range
            if readerScrolled {
                system.scrollOffset = clip.minY
            }
        }
        view.insertText("z", replacementRange: insertion)
        await session.waitForPendingParse()
        let shifted = try #require(displaced)
        try #require(NSMaxRange(shifted) <= insertion.location)
        for _ in 0 ..< 100 where painter.hasPendingCoverageCheck {
            await Task.yield()
        }
        try #require(!painter.hasPendingCoverageCheck)
        let final = try #require(system.visibleUTF16Range)
        #expect(NSLocationInRange(insertion.location + 1, final) == !readerScrolled)
        #expect(view.selectedRange() == NSRange(location: insertion.location + 1, length: 0))
        #expect(model.text == (source as NSString).replacingCharacters(in: insertion, with: "z"))
        #expect(view.string == model.text)
    }
}

@MainActor
private final class ReflowSource {
    var text: String
    init(_ text: String) {
        self.text = text
    }
}
