import AppKit
import EditorCore
import FileCore
@testable import MacDown2
import SwiftUI
import Testing
import Themes
import Workspace

/// ImageRenderer can return a fully coloured prohibition symbol for
/// an AppKit control. Capture the actual hosted view at the same 2x scale.
@MainActor
struct MountedViewCapture {
    let width: Int
    let height: Int
    let nonBlank: Bool

    static func capture(
        _ view: some View, size: CGSize, url: URL, previewHeading: String? = nil,
        verify: (NSView) throws -> Void = { _ in }
    ) async throws -> Self {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor)))
        let frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = host
        window.orderFront(nil)
        defer { window.orderOut(nil); window.contentView = nil; window.close() }
        try await HeadingNativeHarness.requireOwnAccessibilityRole()
        host.layoutSubtreeIfNeeded()
        if let previewHeading {
            try await waitForPreview(previewHeading, in: host)
        }
        host.display()
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        ))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let image = try #require(bitmap.cgImage)
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        try verify(host)
        return Self(width: image.width, height: image.height, nonBlank: isVisuallyNonBlank(image))
    }

    /// A spinner is not the populated Preview. Ignore the source text
    /// view and wait for the actual rendered heading in the visible pane.
    private static func waitForPreview(_ heading: String, in host: NSView) async throws {
        let window = try #require(host.window)
        let deadline = ContinuousClock.now.advanced(by: .seconds(4))
        repeat {
            host.layoutSubtreeIfNeeded()
            let bounds = window.convertToScreen(host.convert(host.bounds, to: nil))
            let nodes = HeadingNativeHarness.nodes(in: host).compactMap { MountedElement($0) }
                .filter { $0.frame.intersects(bounds) }
            if nodes.contains(where: { ($0.role == "AXHeading" || $0.role == "AXStaticText")
                    && $0.text.contains(heading)
            }),
                nodes.contains(where: { $0.text.contains("italic") && !$0.text.contains("*") }) {
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        } while ContinuousClock.now < deadline
        Issue.record("Missing visible Preview heading \(heading) or parsed inline text")
    }

    private static func isVisuallyNonBlank(_ image: CGImage) -> Bool {
        guard let data = image.dataProvider?.data, let ptr = CFDataGetBytePtr(data) else { return false }
        let length = CFDataGetLength(data)
        guard length >= 4 else { return false }
        let first = (ptr[0], ptr[1], ptr[2])
        return stride(from: 0, through: length - 4, by: 4 * 37).contains { index in
            (ptr[index], ptr[index + 1], ptr[index + 2]) != first
        }
    }

    static func settings(locale: Locale, url: URL) async throws -> Self {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = try WelcomeLaunchSessionTests().makeCoordinator(
            root: root, buffer: RecoveryBuffer(recoveryDirectory: root.appendingPathComponent("Recovery")),
            sessionStore: WorkspaceSessionStore(fileURL: root.appendingPathComponent("session.json"))
        )
        let view = SettingsView()
            .environment(\.locale, locale)
            .environment(\.windowCoordinator, coordinator)
            .environment(\.themeController, coordinator.themeController)
            .environment(\.appSettings, coordinator.appSettings)
        let width = SettingsView.paneWidth(labels: SettingsView.Titles(locale: locale).labels,
                                           displayWidth: NSScreen.main?.visibleFrame.width ?? .infinity)
        return try await capture(view, size: CGSize(width: width, height: SettingsView.contentSize.height),
                                 url: url) { host in
            let controls = HeadingNativeHarness.nodes(in: host).compactMap { $0 as? any NSAccessibilityProtocol }
            #expect(controls.contains { $0.accessibilityRole() == .checkBox },
                    "The General pane must contain its real folder controls")
        }
    }
}

/// SwiftUI exposes native attributes dynamically. A node need not
/// conform to AppKit's entire NSAccessibilityProtocol.
@MainActor
struct MountedElement {
    let identifier: String?
    let role: String
    let text: String
    let frame: CGRect

    init?(_ node: NSObject) {
        func attribute(_ key: String) -> Any? {
            guard node.responds(to: NSSelectorFromString(key)) else { return nil }
            return node.value(forKey: key)
        }
        guard let name = attribute("accessibilityRole") as? String,
              let bounds = attribute("accessibilityFrame") as? NSValue else { return nil }
        role = name
        identifier = attribute("accessibilityIdentifier") as? String
        text = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"]
            .compactMap { attribute($0) as? String }.first { !$0.isEmpty } ?? ""
        frame = bounds.rectValue
    }
}

/// Use the document's own stores and live source identity. Without a
/// registered controller Preview can stay in its pending, literal state.
@MainActor
struct MountedEditor {
    private let root: URL
    private let coordinator: WindowCoordinator
    let controller: WindowController

    private let source: String

    init(layout: PreviewLayoutMode, text: String, appearance: ThemeAppearance = .light) throws {
        source = text
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        coordinator = try WelcomeLaunchSessionTests().makeCoordinator(
            root: root, buffer: RecoveryBuffer(recoveryDirectory: root.appendingPathComponent("Recovery")),
            sessionStore: WorkspaceSessionStore(fileURL: root.appendingPathComponent("session.json"))
        )
        coordinator.themeController.setAppearance(appearance)
        try #require(coordinator.themeController.current.appearance == appearance)
        let model = coordinator.makeWindowModel()
        model.newDocument()
        model.tabStore.updateActiveDocument { $0.edited(text: text) }
        let active = try #require(model.tabStore.activeTabID)
        model.tabStore.setPreviewLayout(layout, for: active)
        controller = WindowController(
            model: model, coordinator: coordinator, themeController: coordinator.themeController,
            grammarRegistry: coordinator.grammarRegistry, fileTreePreferences: coordinator.fileTreePreferences,
            initialContentController: NSHostingController(rootView: EmptyView())
        )
        coordinator.controllers = [controller]
    }

    var view: some View {
        ContentAreaView(
            model: controller.model, editorStore: controller.editorStore, findStore: controller.findStore,
            highlightStore: controller.highlightStore, parseStore: controller.parseStore,
            jsonAnalysisStore: controller.jsonAnalysisStore, themeController: controller.themeController,
            outlineController: controller.outlineController, externalFileController: controller.externalFileController
        )
        .environment(\.windowCoordinator, coordinator)
        .environment(\.appSettings, coordinator.appSettings)
        .environment(\.previewResourceWindowState, controller.previewResourceState)
        .environment(\.markdownPreviewNavigation, controller.markdownPreviewNavigation)
    }

    func verifyEditor(_ host: NSView) throws {
        let editors = HeadingNativeHarness.nodes(in: host).compactMap { $0 as? EditorTextView }
        let editor = try #require(editors.first { $0.window === host.window && !$0.visibleRect.isEmpty })
        #expect(editor.string.utf8.elementsEqual(source.utf8))
    }

    func dispose() {
        coordinator.removeController(controller)
        controller.close()
        try? FileManager.default.removeItem(at: root)
    }
}
