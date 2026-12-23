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
            for width: CGFloat in [84, 120, 150, 280, 398] {
                let narrow = host.sizeThatFits(in: CGSize(width: width, height: 600))
                #expect(narrow.width <= width, "Find controls overflow in \(language)")
                #expect(narrow.height > wide.height, "Controls should wrap in \(language)")
            }
        }
    }

    @Test func aFindOptionExposesItsFullNameAndState() async throws {
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        let name = "Regular Expression"
        let control = bar()
        let host = NSHostingView(rootView: control.optionToggle(".*", isOn: .constant(false), help: name))
        let frame = NSRect(x: 0, y: 0, width: 96, height: 42)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        for enabled in [false, true] {
            host.rootView = control.optionToggle(".*", isOn: .constant(enabled), help: name)
            host.layoutSubtreeIfNeeded()
            host.display()
            await Task.yield()
            let options = HeadingNativeHarness.nodes(in: host).compactMap { $0 as? any NSAccessibilityProtocol }
            let metadata = options.map { item in
                let value = item.accessibilityValue() as? NSNumber
                return "\(item.accessibilityRole()?.rawValue ?? "-") \(item.accessibilityLabel() ?? "-") "
                    + "\(item.accessibilityTitle() ?? "-") \(value?.stringValue ?? "-")"
            }
            let option = try #require(options.first {
                $0.accessibilityLabel() == name || $0.accessibilityTitle() == name
            }, "Expected the full option name in \(metadata)")
            #expect((option.accessibilityValue() as? NSNumber)?.boolValue == enabled)
        }
    }
}
