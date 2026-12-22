import Foundation
import OSLog
import QuickLookBoundary
import QuickLookSource
import QuickLookUI

/// The selected-file open and sandboxed worker share one reply budget.
/// Return only the last complete passive snapshot, including source fallback.
final class MarkdownQuickLookProvider: QLPreviewProvider, QLPreviewingController {
    private static let timing = Logger(subsystem: "app.mostlytext.quicklook", category: "reply")

    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let started = ProcessInfo.processInfo.systemUptime
        let replyBy = started + QuickLookSourceBudget.replyTimeout
        let selectedURL = request.fileURL
        let selected = try await QuickLookSelectedFileOpener.open(selectedURL)
        guard let html = await QuickLookWorkerClient.renderSource(selected, replyByUptime: replyBy) else {
            throw QuickLookSourceError.readFailed
        }
        try Task.checkCancellation()
        let payload = Payload(html: html)
        let reply = QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 640, height: 480)) { _ in
            payload.html
        }
        reply.stringEncoding = .utf8
        // Provider entry through prepared reply. No URL, source, title or
        // document identifier. Finder presentation happens after this point.
        let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1_000_000)
        Self.timing.debug("Prepared reply in \(elapsed, privacy: .public) us")
        return reply
    }

    private final class Payload: Sendable {
        let html: Data

        init(html: Data) {
            self.html = html
        }
    }
}
