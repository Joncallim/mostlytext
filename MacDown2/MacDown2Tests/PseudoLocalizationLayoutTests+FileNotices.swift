import AppKit
import EditorCore
@testable import MacDown2
import SwiftUI
import Testing
@testable import Workspace

extension PseudoLocalizationLayoutTests {
    @Test(arguments: ["en", "fr", "ja", "pl"])
    func conflictChoicesRemainReadable(_ language: String) async throws {
        let names = ["externalConflictUseDiskButton", "externalConflictKeepMineButton", "externalConflictNotNowButton"]
        try await check(.conflict, names, language)
        if language == "fr" {
            try await check(.conflict, names, language, .rightToLeft)
        }
    }

    @Test func monitorAndRecoveryActionsRemainReachable() async throws {
        try await check(.unavailable(.permissionDenied), ["externalBackingSaveAsButton"], "fr")
        try await check(.monitorFailed("test"), ["externalMonitorRetryButton"], "ja")
        let name = String(repeating: "a", count: 64) + ".00112233-4455-6677-8899-aabbccddeeff.recovery.md"
        for component in [name, String(repeating: "Long-name-", count: 23) + ".md"] {
            let url = URL(fileURLWithPath: "/tmp").appendingPathComponent(component)
            try await check(.recoveryCleanup(url), [
                "externalRecoveryCleanupRevealButton", "externalRecoveryCleanupRetryButton",
                "externalRecoveryCleanupSaveAsButton",
            ], "pl")
        }
    }

    @Test func failedSaveAndRecoveryOnlyOfferAvailableActions() async throws {
        let fixture = try MountedEditor(layout: .editorOnly, text: "Keep my edits")
        defer { fixture.dispose() }
        let model = fixture.controller.model
        let document = try #require(model.activeDocument)
        let coordinator = try #require(fixture.controller.coordinator)
        let notice = WorkspaceRecoveryRequiredNotice(model: model).environment(\.windowCoordinator, coordinator)
        model.lastError = model.saveFailure(POSIXError(.EACCES), for: document, request: .saveAs)
        try await checkNotice(notice, ["saveFailedRetryButton"], "fr")
        model.tabStore.newTab()
        try await checkNotice(notice, ["saveFailedDismissButton"], "ja")
        model.lastError = .destinationOpenInAnotherWindow(name: "Other.md")
        try await checkNotice(notice, ["openDestinationSaveAsButton", "openDestinationDismissButton"], "pl")
        model.lastError = .recoveryCleanupRequired(nil)
        try await checkNotice(notice, ["recoveryCleanupRetryButton", "recoveryCleanupSaveAsButton"], "fr")
        let file = URL(fileURLWithPath: "/tmp/" + String(repeating: "b", count: 64) + ".recovery.md")
        model.lastError = .recoveryCleanupRequired(file)
        try await checkNotice(notice, [
            "recoveryCleanupRevealButton", "recoveryCleanupRetryButton", "recoveryCleanupSaveAsButton",
        ], "pl", file: file)
    }

    @Test func longDestinationNamesKeepTheirRecoveryActionsInView() async throws {
        let model = WorkspaceModel(tabStore: TabStore(sessionStore: NoOpSessionStore()))
        let notice = WorkspaceRecoveryRequiredNotice(model: model)
        let name = String(repeating: "Long-name-", count: 23) + ".md"
        let file = URL(fileURLWithPath: "/tmp").appendingPathComponent(name)
        model.lastError = .conditionalPublicationRecoveryRequired(file)
        try await checkNotice(notice, [
            "conditionalPublicationRevealButton", "conditionalPublicationSaveAsButton",
        ], "fr", file: file)
        model.lastError = .destinationOpenInAnotherWindow(name: name)
        try await checkNotice(notice, ["openDestinationSaveAsButton", "openDestinationDismissButton"], "ja", file: file)
        model.lastError = .recoveryCleanupRequired(file)
        try await checkNotice(notice, [
            "recoveryCleanupRevealButton", "recoveryCleanupRetryButton", "recoveryCleanupSaveAsButton",
        ], "pl", file: file)
    }

    @Test(arguments: [true, false])
    func conflictKeepsTheEditorUsableWhileResizing(wrapping: Bool) async throws {
        let fixture = try MountedEditor(layout: .editorOnly, text: "A draft that should not change.")
        defer { fixture.dispose() }
        let coordinator = try #require(fixture.controller.coordinator)
        coordinator.appSettings.editor.wrapsLines = wrapping
        let host = NSHostingView(rootView: fixture.view.environment(\.locale, Locale(identifier: "fr")))
        let frame = NSRect(x: 0, y: 0, width: 700, height: 266)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil; window.close() }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        host.layoutSubtreeIfNeeded()
        let editors = HeadingNativeHarness.nodes(in: host).compactMap { $0 as? EditorTextView }
        let editor = try #require(editors.first)
        try #require(window.makeFirstResponder(editor))
        let range = NSRange(location: 2, length: 5)
        editor.setSelectedRange(range)
        let scroll = try #require(editor.enclosingScrollView)
        try #require(scroll.hasHorizontalScroller == !wrapping)
        if !wrapping {
            scroll.scrollerStyle = .legacy
        }
        fixture.controller.externalFileController.notice = .conflict
        for width in [700, 400, 228, 186, 193, 700, 225, 224, 700] {
            window.setContentSize(.init(width: CGFloat(width), height: frame.height))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let controls = HeadingNativeHarness.nodes(in: host).compactMap { MountedElement($0) }
            let actions = controls.filter { $0.identifier?.hasPrefix("externalConflict") == true }
            let bounds = window.convertToScreen(host.convert(host.bounds, to: nil)).insetBy(dx: -1, dy: -1)
            let viewport = window.convertToScreen(editor.convert(editor.visibleRect, to: nil))
            let height = viewport.intersection(bounds).height
            print("Conflict editor width \(width), wrapping \(wrapping), visible height \(height)")
            #expect(abs(host.bounds.height - frame.height) < 1)
            #expect(abs(host.bounds.width - CGFloat(width)) < 1)
            #expect(actions.count == 3)
            let visible = try revealActions(actions, host: host, window: window)
            #expect(bounds.contains(visible))
            #expect(!viewport.intersects(visible))
            #expect(viewport.intersection(bounds).height >= (editor.font?.pointSize ?? 13))
            #expect(window.firstResponder === editor)
            #expect(editor.selectedRange() == range)
            try fixture.verifyEditor(host)
        }
    }

    /// The first scroller above the editor owns the conflict notice.
    /// Re-read each frame after scrolling. Screen coordinates from the
    /// preceding action do not describe the next button any more.
    private func revealActions(
        _ actions: [MountedElement], host: NSView, window: NSWindow
    ) throws -> CGRect {
        let scrolls = HeadingNativeHarness.nodes(in: host).compactMap { $0 as? NSScrollView }
        func visible(_ scroll: NSScrollView) -> CGRect {
            let clip = scroll.contentView
            return window.convertToScreen(clip.convert(clip.bounds, to: nil))
        }
        let scroll = try #require(scrolls.max { visible($0).maxY < visible($1).maxY })
        let viewport = visible(scroll)
        let document = try #require(scroll.documentView)
        for action in actions {
            func currentFrame() throws -> CGRect {
                let controls = HeadingNativeHarness.nodes(in: host).compactMap { MountedElement($0) }
                let current = try #require(controls.first { $0.identifier == action.identifier })
                return current.frame
            }
            let target = try document.convert(window.convertFromScreen(currentFrame()), from: nil)
            document.scrollToVisible(target)
            host.layoutSubtreeIfNeeded()
            let frame = try currentFrame()
            print("REACHED \(action.text) \(viewport) \(frame)")
            #expect(viewport.insetBy(dx: -1, dy: -1).contains(frame))
        }
        return viewport
    }

    private func check(
        _ notice: ExternalFileController.Notice, _ names: [String], _ language: String,
        _ direction: LayoutDirection = .leftToRight
    ) async throws {
        let model = WorkspaceModel(tabStore: TabStore(sessionStore: NoOpSessionStore()))
        let controller = ExternalFileController(model: model, editorStore: EditorTextSystemStore(), identity: "choice")
        controller.notice = notice
        let file: URL? = if case let .recoveryCleanup(url) = notice {
            url
        } else {
            nil
        }
        try await checkNotice(ExternalFileStatusView(controller: controller), names, language, direction, file: file)
    }

    private func checkNotice(
        _ notice: some View, _ names: [String], _ language: String,
        _ direction: LayoutDirection = .leftToRight, file: URL? = nil
    ) async throws {
        let view = notice
            .environment(\.locale, Locale(identifier: language))
            .environment(\.layoutDirection, direction)
        let host = NSHostingView(rootView: view)
        let frame = NSRect(x: 0, y: 0, width: 1100, height: 200)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil; window.close() }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        var full = [String: MountedElement]()
        for width in [1100, 700, 567, 400, 228, 186, 700] {
            window.setContentSize(.init(width: width, height: 200))
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let bounds = window.convertToScreen(host.convert(host.bounds, to: nil))
            #expect(abs(bounds.width - CGFloat(width)) < 1)
            let nodes = HeadingNativeHarness.nodes(in: host)
            let controls = nodes.compactMap { MountedElement($0) }
            let scrolls = nodes.compactMap { $0 as? NSScrollView }
            let clip = try #require(scrolls.max { $0.frame.width < $1.frame.width }?.contentView)
            let visible = window.convertToScreen(clip.convert(clip.bounds, to: nil))
            #expect(bounds.insetBy(dx: -1, dy: -1).contains(visible))
            if let file {
                #expect(controls.contains { $0.text.contains(file.lastPathComponent) })
            }
            try checkActions(names, controls: controls, visible: visible, full: &full)
        }
    }

    /// Native scroll indicators can also expose buttons. Require exactly
    /// one of each app action at its full title and without overlap.
    private func checkActions(
        _ names: [String], controls: [MountedElement], visible: CGRect,
        full: inout [String: MountedElement]
    ) throws {
        let prefixes = ["external", "saveFailed", "openDestination", "recoveryCleanup", "conditionalPublication"]
        let buttons = controls.filter { element in
            guard element.role == "AXButton", let identifier = element.identifier else { return false }
            return prefixes.contains { identifier.hasPrefix($0) }
        }
        #expect(buttons.count == names.count)
        let compact = visible.width < 225
        let font = NSFont.systemFont(ofSize: compact ? NSFont.smallSystemFontSize : NSFont.systemFontSize)
        for name in names {
            let button = try #require(buttons.first { $0.identifier == name })
            let title = button.text
            let rect = button.frame
            let natural = (title as NSString).size(withAttributes: [.font: font]).width
            print("BANNER \(visible) \(name) \(rect) text=\(natural) \(title)")
            #expect(!title.isEmpty)
            #expect(rect.width >= natural, "The action must fit its whole title")
            #expect(!buttons.contains { $0.identifier != name && $0.frame.intersects(rect) })
            #expect(visible.insetBy(dx: -1, dy: -1).contains(rect), "\(name) \(visible) \(rect)")
            let reference = full[name, default: button]
            #expect(reference.text == title)
            if !compact {
                #expect(abs(rect.width - reference.frame.width) <= 1)
            }
            full[name] = reference
        }
    }
}
