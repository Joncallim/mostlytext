import Preview
import SwiftUI

/// The current Markdown Preview's source navigation, shared with window commands.
@MainActor
final class MarkdownPreviewNavigation {
    var mounted: (tabID: UUID, scroll: ScrollSyncController)?

    /// Only restored Markdown tabs with a saved offset need this handoff.
    /// Layout, attachment and parsing can finish in any order. Coalesce
    /// callbacks for the same mount outside SwiftUI's layout transaction.
    var restoringTabID: UUID?
    private weak var scheduled: ScrollSyncController?

    func alignWhenReady(tabID: UUID, scroll: ScrollSyncController, attempt: @escaping @MainActor () -> Bool) {
        guard restoringTabID == tabID, mounted?.scroll === scroll, scheduled !== scroll else { return }
        scheduled = scroll
        Task { @MainActor [weak self] in
            guard let self, scheduled === scroll else { return }
            defer { scheduled = nil }
            guard restoringTabID == tabID, mounted?.tabID == tabID, mounted?.scroll === scroll, attempt()
            else { return }
            restoringTabID = nil
        }
    }
}

extension EnvironmentValues {
    @Entry var markdownPreviewNavigation: MarkdownPreviewNavigation?
}
