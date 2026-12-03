import Foundation
import OSLog
import QuickLookSource
import QuickLookUI

/// The first production Quick Look slice publishes only a passive source view.
/// Derived rendering remains behind the bounded-worker acceptance gate.
final class MarkdownQuickLookProvider: QLPreviewProvider, QLPreviewingController {
    private static let budgetLog = Logger(subsystem: "app.mostlytext.quicklook.budget", category: "prepared-reply")

    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let start = ProcessInfo.processInfo.systemUptime
        let selectedURL = request.fileURL
        let name = selectedURL.lastPathComponent
        let budgetFixture = selectedURL.deletingLastPathComponent().standardizedFileURL.path
            == "/Users/runner/work/_temp/mostlytext-reply-budget"
            && name.range(of: #"^budget-(ordinary|technical)-[0-9]{2}\.md$"#, options: .regularExpression) != nil
        var prepared = false
        if budgetFixture {
            Self.budgetLog.notice("begin fixture=\(name, privacy: .public) uptime=\(start)")
        }
        defer {
            if budgetFixture && !prepared {
                Self.budgetLog.notice("refused fixture=\(name, privacy: .public) uptime=\(start)")
            }
        }
        let selected = try await QuickLookSelectedFileOpener.open(selectedURL)
        guard let html = await QuickLookWorkerClient.renderSource(selected) else {
            throw QuickLookSourceError.readFailed
        }
        try Task.checkCancellation()
        let payload = Payload(html: html)
        let reply = QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 640, height: 480)) { _ in
            payload.html
        }
        reply.stringEncoding = .utf8
        if budgetFixture {
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            Self.budgetLog.notice("prepared fixture=\(name, privacy: .public) uptime=\(start) seconds=\(elapsed) bytes=\(html.count)")
        }
        prepared = true
        return reply
    }

    private final class Payload: Sendable {
        let html: Data

        init(html: Data) {
            self.html = html
        }
    }
}
