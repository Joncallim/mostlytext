import Preview
import SwiftUI

/// The current Markdown Preview's source navigation, shared with window commands.
@MainActor
final class MarkdownPreviewNavigation {
    var mounted: (tabID: UUID, scroll: ScrollSyncController)?
}

extension EnvironmentValues {
    @Entry var markdownPreviewNavigation: MarkdownPreviewNavigation?
}
