import AppKit
import EditorCore
@testable import MacDown2
import SwiftUI
import Testing
import Workspace

extension PseudoLocalizationLayoutTests {
    @Test(arguments: ["en", "fr", "ja", "pl"])
    func conflictChoicesRemainReadable(_ language: String) async throws {
        let model = WorkspaceModel(tabStore: TabStore())
        model.newDocument()
        let controller = ExternalFileController(model: model, editorStore: EditorTextSystemStore(), identity: "choice")
        controller.notice = .conflict
        let view = ExternalFileStatusView(controller: controller).environment(\.locale, Locale(identifier: language))
        let host = NSHostingView(rootView: view)
        let frame = NSRect(x: 0, y: 0, width: 700, height: 200)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.close() }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        let names = ["externalConflictUseDiskButton", "externalConflictKeepMineButton", "externalConflictNotNowButton"]
        for width in [700, 400, 228, 1100] {
            window.setContentSize(.init(width: width, height: 200))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let bounds = window.convertToScreen(host.convert(host.bounds, to: nil))
            #expect(abs(bounds.width - CGFloat(width)) < 1)
            let buttons = HeadingNativeHarness.nodes(in: host).compactMap { FileAction($0) }
            #expect(buttons.count == names.count)
            for name in names {
                let button = try #require(buttons.first { $0.identifier == name })
                let title = button.title
                let rect = button.frame
                let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
                let natural = (title as NSString).size(withAttributes: [.font: font]).width
                print("BANNER \(language) \(width) \(name) \(rect) full=\(natural) \(title)")
                #expect(!title.isEmpty && !title.hasSuffix("…"))
                #expect(bounds.insetBy(dx: -1, dy: -1).contains(rect))
                #expect(rect.width >= natural, "The action must fit its whole title")
            }
        }
    }
}

/// SwiftUI exposes the native attributes dynamically. Its accessibility
/// nodes need not conform to AppKit's whole NSAccessibilityProtocol.
@MainActor
private struct FileAction {
    let identifier: String
    let title: String
    let frame: CGRect

    init?(_ node: NSObject) {
        func attribute(_ key: String) -> Any? {
            guard node.responds(to: NSSelectorFromString(key)) else { return nil }
            return node.value(forKey: key)
        }
        guard attribute("accessibilityRole") as? String == NSAccessibility.Role.button.rawValue,
              let name = attribute("accessibilityIdentifier") as? String,
              let bounds = attribute("accessibilityFrame") as? NSValue else { return nil }
        identifier = name
        title = [attribute("accessibilityLabel"), attribute("accessibilityTitle")]
            .compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
        frame = bounds.rectValue
    }
}
