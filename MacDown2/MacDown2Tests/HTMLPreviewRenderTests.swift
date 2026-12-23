import AppKit
import FileCore
import Foundation
@testable import MacDown2
import SwiftUI
import Testing
import WebKit

/// The HTML preview served its main document with no `Content-Type`, so WebKit reported it as not showable,
/// the host's navigation-response policy cancelled it (error 102, deliberately ignored) and the pane stayed
/// blank. This loads through the real scheme handler in a real `WKWebView`.
@MainActor
struct HTMLPreviewRenderTests {
    @Test func selectableSourceFollowsExactUnicodeChanges() throws {
        func textView(in view: NSView) -> NSTextView? {
            if let text = view as? NSTextView {
                return text
            }
            for subview in view.subviews {
                if let result = textView(in: subview) {
                    return result
                }
            }
            return nil
        }

        let original = "<p>\u{E9}</p>"
        let source = "<p>e\u{301}</p>"
        let host = NSHostingView(rootView: HTMLSourceView(source: SourceAnalysisText(original)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 260),
                              styleMask: .titled, backing: .buffered, defer: false)
        defer { window.orderOut(nil) }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let view = try #require(textView(in: host))
        #expect(view.string.utf8.elementsEqual(original.utf8))
        let pane = HTMLSourceView(source: SourceAnalysisText(source))
        host.rootView = pane
        host.layoutSubtreeIfNeeded()
        #expect(textView(in: host) === view)
        #expect(view.string.utf8.elementsEqual(source.utf8))
        let selection = NSRange(location: 3, length: 2)
        view.setSelectedRange(selection)
        host.rootView = pane
        host.layoutSubtreeIfNeeded()
        #expect(view.selectedRange() == selection)
    }

    @Test func theMainDocumentActuallyRenders() async throws {
        let coordinator = HTMLPreviewView.Coordinator()
        let webView = coordinator.makeWebView()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("page.html")
        try "<!doctype html><html><body><p>rendered-marker</p></body></html>".write(
            to: file, atomically: true, encoding: .utf8
        )
        let document = try FileDocument(fileURL: file).load()

        coordinator.preview(document: document, in: webView)

        var text = ""
        var lastError = ""
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        while text != "rendered-marker", ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
            do {
                text = try await webView
                    .evaluateJavaScript("document.body ? document.body.innerText : ''") as? String ?? ""
            } catch {
                lastError = "\(error)"
            }
        }
        coordinator.dispose(webView: webView)

        #expect(
            text == "rendered-marker",
            "url=\(String(describing: webView.url)) loading=\(webView.isLoading) error=\(lastError)"
        )
    }
}
