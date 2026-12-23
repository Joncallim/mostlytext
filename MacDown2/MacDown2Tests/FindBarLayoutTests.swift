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

    @Test func inactiveOptionsDrawTheirLabels() throws {
        let control = bar()
        func content(_ title: String) -> some View {
            control.optionToggle(title, isOn: .constant(false), help: "Find option")
                .frame(width: 100, height: 42)
                .background(Color.white)
                .environment(\.colorScheme, .light)
        }
        let host = NSHostingView(rootView: content("Aa"))
        let frame = NSRect(x: 0, y: 0, width: 100, height: 42)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        // The same button chrome must yield different pixels for distinct
        // labels. This does not depend on a particular accent or font raster.
        func pixels(_ title: String) throws -> Data {
            host.rootView = content(title)
            host.layoutSubtreeIfNeeded()
            host.display()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return try #require(bitmap.representation(using: .png, properties: [:]))
        }
        let letters = try pixels("Aa")
        #expect(try pixels(".*") != letters)
    }
}
