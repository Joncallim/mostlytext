import Foundation
import OSLog
import QuickLookSource
import QuickLookUI

/// The first production Quick Look slice publishes only a passive source view.
/// Derived rendering remains behind the bounded-worker acceptance gate.
final class MarkdownQuickLookProvider: QLPreviewProvider, QLPreviewingController {
    private static let trace = Logger(subsystem: "app.mostlytext.quicklook.provider", category: "request")

    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        Self.trace.notice("Provider entered at \(ProcessInfo.processInfo.systemUptime)")
        defer { Self.trace.notice("Provider exited at \(ProcessInfo.processInfo.systemUptime)") }
        let selectedURL = request.fileURL
        let selected = try await QuickLookSelectedFileOpener.open(selectedURL)
        Self.trace.notice("Selected descriptor admitted at \(ProcessInfo.processInfo.systemUptime)")
        guard let html = await QuickLookWorkerClient.renderSource(selected) else {
            throw QuickLookSourceError.readFailed
        }
        try Task.checkCancellation()
        let payload = Payload(html: html)
        let reply = QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 640, height: 480)) { _ in
            Self.trace.notice("Preview data requested at \(ProcessInfo.processInfo.systemUptime)")
            return payload.html
        }
        reply.stringEncoding = .utf8
        Self.trace.notice("Provider returning reply: \(html.count) bytes at \(ProcessInfo.processInfo.systemUptime)")
        return reply
    }

    private final class Payload: Sendable {
        let html: Data

        init(html: Data) {
            self.html = html
        }
    }
}
