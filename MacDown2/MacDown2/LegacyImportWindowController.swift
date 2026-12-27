import AppKit
import AppSettings
import SwiftUI

/// Keep an explicit way to continue while the normal document owners do not
/// yet exist. Closing a placeholder must not dismiss the import accidentally.
@MainActor
final class LegacyImportWindowController: NSWindowController, NSWindowDelegate {
    init(startup: ApplicationMigrationStartup) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: ApplicationMigrationView.size),
                              styleMask: [.titled, .miniaturizable], backing: .buffered, defer: false)
        window.title = String(localized: "MostlyText Migration")
        let content = NSHostingView(rootView: ApplicationMigrationView(startup: startup))
        // AppKit owns this nonresizable window throughout startup. Changing
        // phases must not animate a window resize during a layout pass.
        content.sizingOptions = []
        window.contentView = content
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func windowShouldClose(_: NSWindow) -> Bool {
        false
    }
}
