import AppKit
import EditorCore
@testable import MacDown2
import SwiftUI
import Testing

@MainActor
@Suite("Find controls in the editor pane", .serialized)
struct FindBarLayoutTests {
    private func bar() -> FindBarView {
        FindBarView(
            model: EditorFindModel(query: "leaf"), recentQueries: [],
            onRememberQuery: { _ in }, onClearRecentQueries: {}, text: "leaf", editor: { nil },
            initialAnchor: 0, onMatchesChanged: { _, _ in }, onNavigationIntent: { 0 },
            onClose: {}, onReplace: { _ in }, onSelectAll: { _ in }
        )
    }

    @Test func aSplitPaneCanDisplayTheWholeBar() {
        for language in ["en", "fr", "pl", "ja"] {
            let host = NSHostingController(rootView: bar().environment(\.locale, Locale(identifier: language)))
            let wide = host.sizeThatFits(in: CGSize(width: 940, height: 600))
            for width: CGFloat in [280, 398] {
                let narrow = host.sizeThatFits(in: CGSize(width: width, height: 600))
                #expect(narrow.width <= width, "Find controls overflow in \(language)")
                #expect(narrow.height > wide.height, "Controls should wrap in \(language)")
            }
        }
    }

    @Test func eachOptionExposesItsFullNameAndState() throws {
        let name = "Regular Expression"
        let control = bar()
        let host = NSHostingView(rootView: control.optionToggle(".*", isOn: .constant(false), help: name))
        let frame = NSRect(x: 0, y: 0, width: 96, height: 42)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        for enabled in [false, true] {
            host.rootView = control.optionToggle(".*", isOn: .constant(enabled), help: name)
            host.layoutSubtreeIfNeeded()
            host.display()
            let children = host.accessibilityChildren() ?? []
            let option = try #require(children.compactMap { $0 as? any NSAccessibilityProtocol }.first)
            #expect(option.accessibilityLabel() == name || option.accessibilityTitle() == name)
            #expect((option.accessibilityValue() as? NSNumber)?.boolValue == enabled)
        }
    }
}
