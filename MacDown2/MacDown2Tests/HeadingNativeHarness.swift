import AppKit
import ApplicationServices
import AppSettings
import CryptoKit
import EditorCore
import Foundation
@testable import MacDown2
import Testing
import Vision
import Workspace

/// Actual application window, SwiftUI Preview and native link actions. This
/// helper is compiled locally and executed only in hosted macOS acceptance.
@MainActor
enum HeadingNativeHarness {
    struct Mounted {
        let fixture: TextFilterCoordinatorTests.Fixture
        let window: NSWindow
        let content: NSView
        let source: String
    }

    private struct PresentationUnavailable: Error {}

    static var lastBadgeDiagnostic = ""

    private final class SidebarState: WorkspaceStateStoring {
        var previewReadingPositions: [UUID: PreviewReadingPosition] = [:]
        var editorReadingPositions: [UUID: EditorReadingPosition] = [:]

        init(sidebarVisible: Bool) {
            self.sidebarVisible = sidebarVisible
        }

        var sidebarVisible: Bool
        var sidebarSectionExpanded = ["outline": true]
        var sidebarSectionOrder: [String] = []
    }

    static func source(lastHeading: String) -> String {
        let paragraphs = (0 ..< 24).map { index in
            "Paragraph \(index). " + String(repeating: "Readable ordinary text. ", count: 30)
        }.joined(separator: "\n\n")
        return "[TOC]\n\n# First\n\n" + paragraphs + "\n\n## \(lastHeading)\n"
    }

    static func mount(
        source: String, layout: PreviewLayoutMode, sidebarVisible: Bool? = nil, wrapsLines: Bool = true
    ) async throws -> Mounted {
        let settings = TestAppSettingsStore()
        settings.editor.wrapsLines = wrapsLines
        let fixture = try TextFilterCoordinatorTests.makeController(
            text: source, workspaceStateStore: sidebarVisible.map { SidebarState(sidebarVisible: $0) },
            appSettings: AppSettingsModel(store: settings)
        )
        var transferred = false
        defer {
            if !transferred {
                MathPreviewLiveSourceTests.dispose(fixture)
            }
        }
        #expect(fixture.coordinator.launchSession == nil, "Each mounted fixture must begin without prior tabs")
        fixture.controller.model.tabStore.setPreviewLayout(layout, for: fixture.tabID)
        let application = NSApplication.shared
        if !NSRunningApplication.current.isFinishedLaunching {
            application.finishLaunching()
        }
        application.activate()
        let window = try #require(fixture.controller.window)
        window.setContentSize(.init(width: 900, height: 600))
        window.animationBehavior = .none
        window.makeKeyAndOrderFront(nil)
        window.makeKey()
        try #require(application.keyWindow === window, "The real app window must own keyboard focus")
        try await requireOwnAccessibilityRole()
        try requireNativePressTransport(restoring: window)
        let content = try #require(window.contentView)
        transferred = true
        return Mounted(fixture: fixture, window: window, content: content, source: source)
    }

    static func requireOwnAccessibilityRole() async throws {
        let process = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        let timeout = AXUIElementSetMessagingTimeout(process, 0.5)
        try #require(timeout == .success)
        var role: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(process, kAXRoleAttribute as CFString, &role)
        let result = (error.rawValue, role as? String)
        try #require(result.0 == AXError.success.rawValue && result.1 == (kAXApplicationRole as String),
                     "Initialize the actual own-process native accessibility client")
    }

    static func previewScroll(in mounted: Mounted, editor: EditorTextSystem) throws -> NSScrollView {
        var result: [NSScrollView] = []
        func visit(_ view: NSView, depth: Int) {
            guard depth < 30 else { return }
            if let scroll = view as? NSScrollView, scroll !== editor.textView.enclosingScrollView,
               scroll.window === mounted.window, let document = scroll.documentView,
               document.bounds.height > scroll.contentView.bounds.height + 50 {
                result.append(scroll)
            }
            for child in view.subviews {
                visit(child, depth: depth + 1)
            }
        }
        visit(mounted.content, depth: 0)
        try #require(result.count == 1, "The real overflowing Preview scroll view must be identifiable")
        return result[0]
    }

    static func wait(
        in mounted: Mounted, stage: String,
        until deadline: ContinuousClock.Instant = .now.advanced(by: .seconds(5)),
        condition: @MainActor () async -> Bool
    ) async throws {
        lastBadgeDiagnostic = ""
        lastLinkClientDiagnostic = "No native link lookup in this stage"
        while ContinuousClock.now < deadline {
            mounted.content.layoutSubtreeIfNeeded()
            mounted.window.displayIfNeeded()
            if ContinuousClock.now < deadline, await condition(), ContinuousClock.now < deadline {
                try #require(NSApp.keyWindow === mounted.window)
                try #require(mounted.fixture.coordinator.controllers.count == 1)
                return
            }
            if ContinuousClock.now >= deadline {
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        let identity = mounted.fixture.tabID.uuidString
        let parse = mounted.fixture.controller.parseStore.existingSession(for: identity)
        let attributes = nodes(in: mounted.content).prefix(150).compactMap { object -> String? in
            guard let accessible = object as? any NSAccessibilityProtocol else { return nil }
            return "\(accessible.accessibilityRole()?.rawValue ?? "nil") " +
                "\(accessible.accessibilityLabel() ?? "nil") \(accessible.accessibilityURL()?.absoluteString ?? "nil")"
        }.joined(separator: "\n")
        Issue.record("""
        Heading Preview stage: \(stage); parsed revision: \(parse?.document?.revision ?? -1);
        published bytes: \(parse?.publishedText?.utf8.count ?? 0); parsing: \(parse?.isParsing ?? false).
        \(lastBadgeDiagnostic)
        \(lastLinkClientDiagnostic)
        Native accessibility attributes:\n\(attributes)
        """)
        throw PresentationUnavailable()
    }

    static func nodes(in view: NSView) -> [NSObject] {
        var result: [NSObject] = []
        var seen: Set<ObjectIdentifier> = []
        func visit(_ object: NSObject, depth: Int) {
            guard depth <= 25, seen.count < 2048, seen.insert(ObjectIdentifier(object)).inserted else { return }
            result.append(object)
            let selector = NSSelectorFromString("accessibilityChildren")
            if object.responds(to: selector),
               let children = object.perform(selector)?.takeUnretainedValue() as? [Any] {
                for case let child as NSObject in children {
                    visit(child, depth: depth + 1)
                }
            }
            if let native = object as? NSView {
                for child in native.subviews {
                    visit(child, depth: depth + 1)
                }
            }
        }
        for case let root as NSObject in [view] + (view.accessibilityChildren() ?? []) +
            NSAccessibility.unignoredChildren(from: [view]) {
            visit(root, depth: 0)
        }
        return result
    }

    static func captureVisiblePreview(_ scroll: NSScrollView, name: String) {
        let environment = ProcessInfo.processInfo.environment
        guard let directory = environment["MOSTLYTEXT_PREVIEW_CAPTURE_DIR"] ??
            environment["TEST_RUNNER_MOSTLYTEXT_PREVIEW_CAPTURE_DIR"]
        else {
            print("Preview visible capture unavailable: test-runner directory was not forwarded")
            return
        }
        let clip = scroll.contentView
        let width = Int(ceil(clip.bounds.width))
        let height = Int(ceil(clip.bounds.height))
        guard width > 0, height > 0,
              let bitmap = clip.bitmapImageRepForCachingDisplay(in: clip.bounds) ??
              NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else {
            print("Preview visible capture unavailable: bitmap allocation failed")
            return
        }
        clip.cacheDisplay(in: clip.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            print("Preview visible capture unavailable: PNG encoding failed")
            return
        }
        let path = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent("\(name).png")
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try data.write(to: path)
            let sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            print("Preview visible capture: \(path.path) bytes=\(data.count) sha256=\(sha256)")
        } catch {
            print("Preview visible capture failed: \(error)")
        }
    }

    /// Ask AppKit to draw the clipped viewport when SwiftUI has not published
    /// the lazy child's accessibility node. This is rendered-view evidence,
    /// not a timestamp for pixels presented by the display compositor.
    static func renderedViewportTextFrame(
        _ text: String, in scroll: NSScrollView, diagnostic: Bool = false,
        matching: ([String]) -> Bool = { _ in true }
    ) -> CGRect? {
        guard let window = scroll.window else {
            if diagnostic {
                print("Preview text recognition unavailable: detached window")
            }
            return nil
        }
        let clip = scroll.contentView
        guard let bitmap = clip.bitmapImageRepForCachingDisplay(in: clip.bounds) else {
            if diagnostic {
                print("Preview text recognition unavailable: bitmap allocation")
            }
            return nil
        }
        clip.cacheDisplay(in: clip.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            if diagnostic {
                print("Preview text recognition unavailable: PNG encoding")
            }
            return nil
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(data: data).perform([request])
        } catch {
            print("Preview visible text recognition failed: \(error)")
            return nil
        }
        let lines = (request.results ?? []).compactMap { observation -> (text: String, box: CGRect)? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return (candidate.string, observation.boundingBox)
        }
        if diagnostic {
            print("Preview rendered viewport text candidates for \(text): \(lines.prefix(12).map(\.text))")
        }
        guard let box = lines.first(where: { $0.text.contains(text) })?.box,
              matching(lines.map(\.text)) else { return nil }
        let clipInWindow = clip.convert(clip.bounds, to: nil)
        let screen = window.convertToScreen(clipInWindow)
        return CGRect(x: screen.minX + box.minX * screen.width,
                      y: screen.minY + box.minY * screen.height,
                      width: box.width * screen.width, height: box.height * screen.height)
    }
}
