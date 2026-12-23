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
                .buttonStyle(.borderless)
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

        // Test the actual foreground on a white background, excluding chrome.
        func ink(_ title: String) throws -> Int {
            host.rootView = content(title)
            host.layoutSubtreeIfNeeded()
            host.display()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            var count = 0
            for x in bitmap.pixelsWide * 2 / 5 ..< bitmap.pixelsWide * 3 / 5 {
                for y in bitmap.pixelsHigh / 3 ..< bitmap.pixelsHigh * 2 / 3 {
                    let color = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                    if color.greenComponent < 0.72, color.alphaComponent > 0.7 {
                        count += 1
                    }
                }
            }
            return count
        }
        let blank = try ink(" ")
        for title in ["Aa", "W", ".*", "Sel"] {
            let foreground = try ink(title)
            #expect(foreground > blank)
        }
    }
}
