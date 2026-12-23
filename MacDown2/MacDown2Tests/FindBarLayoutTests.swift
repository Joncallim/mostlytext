import AppKit
import ApplicationServices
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

    @Test func aFindOptionExposesItsFullNameAndState() async throws {
        let app = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        var role: CFTypeRef?
        try #require(AXUIElementCopyAttributeValue(app, kAXRoleAttribute as CFString, &role) == .success)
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
            let children = (host.accessibilityChildren() ?? []) + NSAccessibility.unignoredChildren(from: [host])
            let options = children.compactMap { $0 as? any NSAccessibilityProtocol }
            let option = try #require(options.first, "No option in \(children)")
            #expect(option.accessibilityLabel() == name || option.accessibilityTitle() == name)
            #expect((option.accessibilityValue() as? NSNumber)?.boolValue == enabled)
        }
    }
}
