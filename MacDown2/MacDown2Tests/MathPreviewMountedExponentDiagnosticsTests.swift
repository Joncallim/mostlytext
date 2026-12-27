import AppKit
import ApplicationServices
import Foundation
@testable import MacDown2
import Math
import Testing
@testable import Textual

/// Uses the real document/window/split-view path implicated by the UID-502 report.
/// The source is disposable and contains only the reported simple exponent cases.
@MainActor
struct MathMountedExponentDiagnosticsTests {
    @Test func productionPreviewPublishesExponentImagesAndCapturesItsPaintedFrame() async throws {
        let source = """
        # Exponent frame

        Plain $E$, $m$, $mc$, $E=mc$ and $x+1$.

        Inline exponents $E=mc^2$, $x^2$ and $x^{2}$.

        $$
        E=mc^2
        $$

        Escaped \\$5 before $x+1$. Prices $12 and $15 remain prose.
        """
        let fixture = try PreviewProductionFixture(source: source)
        defer { fixture.dispose() }
        let window = try #require(fixture.first.window)
        window.setContentSize(.init(width: 900, height: 600))
        window.animationBehavior = .none
        window.makeKeyAndOrderFront(nil)
        try await requireOwnAccessibilityRole()
        let root = try fixture.root()
        let (layout, bitmap) = try await renderedFrame(of: fixture, in: root)
        let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MOSTLYTEXT_EXPONENT_OUTPUT"]
            ?? NSTemporaryDirectory(), isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try layout.write(to: output.appendingPathComponent("mounted-exponents-layout.txt"),
                         atomically: true, encoding: .utf8)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: output.appendingPathComponent("mounted-exponents-frame.png"))
        #expect(bitmap.pixelsWide > 0 && bitmap.pixelsHigh > 0)
        print("Mounted exponent frame: \(bitmap.pixelsWide)x\(bitmap.pixelsHigh); \(output.path)")
    }

    private func renderedFrame(
        of fixture: PreviewProductionFixture,
        in root: NSView
    ) async throws -> (String, NSBitmapImageRep) {
        let inline = MathDiagnosticText.equationLabel("x^2", isDisplay: false)
        // The accessibility elements can appear before Textual has drawn
        // the corresponding lines. Capture one complete layout, never a
        // collection of partial observations from different frames.
        var frame: (String, NSBitmapImageRep)?
        try await fixture.wait("mounted exponent labels and attachment layout", until: {
            root.layoutSubtreeIfNeeded()
            root.displayIfNeeded()
            let mounted = labels(in: root)
            guard mounted.contains(inline),
                  mounted.contains(MathDiagnosticText.equationLabel("E=mc^2", isDisplay: false)),
                  mounted.contains(MathDiagnosticText.equationLabel("x^{2}", isDisplay: false)),
                  mounted.contains(where: { $0.hasPrefix("Display equation:") && $0.contains("E=mc^2") })
            else { return false }
            let reports = PreviewProductionFixture.descendants(root)
                .compactMap { $0 as? Textual.NSTextInteractionView }
                .map { fixture.copyHarness.attachmentLayoutDiagnostics(in: $0) }
            guard Self.hasCompleteLayout(reports),
                  let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds)
            else { return false }
            root.cacheDisplay(in: root.bounds, to: bitmap)
            frame = (reports.joined(separator: "\n--- next native view ---\n"), bitmap)
            return true
        })
        return try #require(frame)
    }

    private static func hasCompleteLayout(_ reports: [String]) -> Bool {
        // Each native view can describe several layouts. Only pair a
        // cached string with runs from that layout, never with the
        // selection, a fresh materialization or an adjacent layout.
        let layouts = reports.flatMap { $0.components(separatedBy: " | ") }
        func rendered(_ prefix: String, attachments: Int) -> Bool {
            layouts.contains { layout in
                let live = layout.components(separatedBy: " fresh=")
                guard live.count == 2 else { return false }
                let fields = live[0].components(separatedBy: " lines=")
                guard fields.count == 2 else { return false }
                let cached = fields[0].components(separatedBy: " cached=")
                guard cached.count == 2 else { return false }
                return cached[1].hasPrefix("text=\"\(prefix)")
                    && cached[1].contains(" attachmentRanges=\(attachments) ")
                    && fields[1].hasSuffix(" actualAttachmentRuns=\(attachments)")
            }
        }
        return rendered("Exponent frame", attachments: 0)
            && rendered("Plain ", attachments: 5)
            && rendered("Inline exponents ", attachments: 3)
            && rendered("\u{FFFC}\"", attachments: 1)
            && rendered("Escaped $5 before ", attachments: 1)
    }

    private func requireOwnAccessibilityRole() async throws {
        let result = await Task.detached {
            let process = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
            let timeout = AXUIElementSetMessagingTimeout(process, 0.5)
            guard timeout == .success else { return (timeout.rawValue, String?.none) }
            var role: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(process, kAXRoleAttribute as CFString, &role)
            return (error.rawValue, role as? String)
        }.value
        try #require(result.0 == AXError.success.rawValue && result.1 == (kAXApplicationRole as String),
                     "The actual native accessibility client must be initialized")
    }

    private func labels(in root: NSView) -> Set<String> {
        var found = Set<String>()
        var seen = Set<ObjectIdentifier>()
        let selector = NSSelectorFromString("accessibilityLabel")
        let children = NSSelectorFromString("accessibilityChildren")
        func visit(_ object: NSObject, depth: Int) {
            guard depth <= 25, seen.count < 2048, seen.insert(ObjectIdentifier(object)).inserted else { return }
            if object.responds(to: selector),
               let value = object.perform(selector)?.takeUnretainedValue() as? String {
                found.insert(value)
            }
            if object.responds(to: children),
               let nested = object.perform(children)?.takeUnretainedValue() as? [Any] {
                for case let child as NSObject in nested {
                    visit(child, depth: depth + 1)
                }
            }
            if let native = object as? NSView {
                for child in native.subviews {
                    visit(child, depth: depth + 1)
                }
            }
        }
        visit(root, depth: 0)
        return found
    }
}
